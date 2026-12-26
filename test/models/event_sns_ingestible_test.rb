require "test_helper"

class EventSnsIngestibleTest < ActiveSupport::TestCase
  setup do
    @source = sources(:betalist)
  end

  test "ingests a Rendering Failure event as event_type_rendering_failure" do
    payload = EventPayload.new({
      "eventType" => "Rendering Failure",
      "mail" => mail("msg-rf"),
      "failure" => { "errorMessage" => "Attribute 'name' is not present", "templateName" => "welcome" }
    })

    events = Event.ingest(payload, source: @source)

    assert_equal 1, events.size
    assert events.first.event_type_rendering_failure?
    assert_equal "welcome", events.first.event_data["templateName"]
  end

  test "records the bounce type and SES subtype on bounce events" do
    payload = EventPayload.new({
      "eventType" => "Bounce",
      "mail" => mail("msg-bounce"),
      "bounce" => {
        "bounceType" => "Transient",
        "bounceSubType" => "MailboxFull",
        "timestamp" => "2024-01-01T12:00:00.000Z",
        "bouncedRecipients" => [ { "emailAddress" => "r@example.com", "status" => "4.2.2", "diagnosticCode" => "smtp; 452-4.2.2 over quota" } ]
      }
    })

    event = Event.ingest(payload, source: @source).first

    assert_equal "Transient", event.bounce_type
    assert_equal "MailboxFull", event.bounce_subtype
  end

  test "stores open and click details in event_data" do
    open = EventPayload.new({
      "eventType" => "Open",
      "mail" => mail("msg-oc"),
      "open" => { "timestamp" => "2024-01-01T12:00:00.000Z", "userAgent" => "Mozilla/5.0", "ipAddress" => "1.2.3.4" }
    })
    click = EventPayload.new({
      "eventType" => "Click",
      "mail" => mail("msg-oc"),
      "click" => { "timestamp" => "2024-01-01T12:05:00.000Z", "userAgent" => "Mozilla/5.0", "ipAddress" => "1.2.3.4", "link" => "https://example.com" }
    })

    open_event = Event.ingest(open, source: @source).first
    click_event = Event.ingest(click, source: @source).first

    assert_equal "Mozilla/5.0", open_event.event_data["userAgent"]
    assert_equal "https://example.com", click_event.event_data["link"]
  end

  test "records repeat opens of the same message as separate events" do
    first = EventPayload.new({
      "eventType" => "Open",
      "mail" => mail("msg-repeat"),
      "open" => { "timestamp" => "2024-01-01T12:00:00.000Z" }
    })
    second = EventPayload.new({
      "eventType" => "Open",
      "mail" => mail("msg-repeat"),
      "open" => { "timestamp" => "2024-01-01T13:00:00.000Z" }
    })

    assert_difference -> { Event.where(ses_message_id: "msg-repeat").count }, 2 do
      Event.ingest(first, source: @source)
      Event.ingest(second, source: @source)
    end
  end

  test "stamps the source's first_event_at on first ingest and leaves it afterwards" do
    source = accounts(:instance).sources.create!(name: "Fresh")
    first = EventPayload.new({ "eventType" => "Send", "mail" => mail("msg-a", timestamp: "2026-09-01T10:00:00.000Z") })
    second = EventPayload.new({ "eventType" => "Send", "mail" => mail("msg-b", timestamp: "2026-09-02T10:00:00.000Z") })

    Event.ingest(first, source: source)
    assert_equal Time.utc(2026, 9, 1, 10), source.reload.first_event_at

    Event.ingest(second, source: source)
    assert_equal Time.utc(2026, 9, 1, 10), source.reload.first_event_at
  end

  test "stamps first_event_at even when the events already exist" do
    # A crash between event creation and the stamp leaves the webhook
    # unprocessed; the SNS retry finds the events instead of creating them.
    source = accounts(:instance).sources.create!(name: "Crashed")
    payload = EventPayload.new({ "eventType" => "Send", "mail" => mail("msg-crash", timestamp: "2026-09-01T10:00:00.000Z") })

    Event.ingest(payload, source: source)
    Source.where(id: source.id).update_all(first_event_at: nil)
    source.reload

    assert_no_difference -> { Event.where(ses_message_id: "msg-crash").count } do
      Event.ingest(payload, source: source)
    end
    assert_equal Time.utc(2026, 9, 1, 10), source.reload.first_event_at
  end

  test "stores no more events than SES allows recipients" do
    recipients = Array.new(500) { |i| "r#{i}@example.com" }
    payload = EventPayload.new({ "eventType" => "Send", "mail" => mail("msg-many").merge("destination" => recipients) })

    assert_difference -> { Event.count }, Event::SnsIngestible::MAX_RECIPIENTS do
      Event.ingest(payload, source: @source)
    end
  end

  test "leaves the raw payload on the webhook instead of copying it to each event" do
    sns_message = {
      "Type" => "Notification", "MessageId" => "sns-raw", "Timestamp" => "2024-01-01T10:00:00.000Z",
      "Message" => { "eventType" => "Send", "mail" => mail("msg-raw") }.to_json
    }

    Webhook.process(sns_message, source: @source)

    event = Event.find_by!(ses_message_id: "msg-raw")
    assert_empty event.raw_payload
    assert_equal sns_message, event.webhook.raw_payload
  end

  test "ignores an event that names another account's message" do
    Event.ingest(EventPayload.new({ "eventType" => "Send", "mail" => mail("msg-theirs") }), source: @source)
    message = Message.find_by!(ses_message_id: "msg-theirs")
    other = Account.create!(name: "Other", approved_at: Time.current).sources.create!(name: "Other")

    forged = EventPayload.new({ "eventType" => "Bounce", "mail" => mail("msg-theirs"),
      "bounce" => { "bounceType" => "Permanent", "timestamp" => "2024-01-01T12:00:00.000Z",
        "bouncedRecipients" => [ { "emailAddress" => "forged@example.com" } ] } })

    assert_no_difference -> { Event.count } do
      assert_nil Event.ingest(forged, source: other)
    end
    assert_equal [ "send" ], message.events.pluck(:event_type)
    assert_nil other.reload.first_event_at
  end

  test "accepts an event for a message first seen by another source of the same account" do
    Event.ingest(EventPayload.new({ "eventType" => "Send", "mail" => mail("msg-shared") }), source: @source)
    sibling = @source.account.sources.create!(name: "Sibling")
    open = EventPayload.new({ "eventType" => "Open", "mail" => mail("msg-shared"), "open" => { "timestamp" => "2024-01-01T12:00:00.000Z" } })

    assert_equal 1, Event.ingest(open, source: sibling).size
  end

  private

  def mail(message_id, timestamp: "2024-01-01T10:00:00.000Z")
    {
      "timestamp" => timestamp,
      "messageId" => message_id,
      "source" => "sender@example.com",
      "destination" => [ "r@example.com" ],
      "commonHeaders" => { "subject" => "Hello" }
    }
  end
end
