require "test_helper"

class EventsControllerTest < ActionDispatch::IntegrationTest
  setup do
    sign_in_to accounts(:instance)
    @source = sources(:betalist)
  end

  test "index renders filter chips with counts" do
    get source_events_path(@source)

    assert_response :success
    assert_match "marc@example.com", response.body
    # 2 sends in the default window (welcome + digest)
    assert_select "input[name='event_types[]'][value=send] ~ span", text: /Sent\s*2/
  end

  test "index with search skips chip counts and still paginates" do
    get source_events_path(@source, query: "marc")

    assert_response :success
    assert_match "marc@example.com", response.body
    assert_no_match "john@example.com", response.body
    assert_select "input[name='event_types[]'][value=send] ~ span", text: /\A\s*Sent\s*\z/
  end

  test "index with search paginates past the first page" do
    message = messages(:welcome)
    60.times do |i|
      message.events.create!(source: @source, ses_message_id: message.ses_message_id, event_type: "Send",
        event_at: 1.hour.ago + i.seconds, recipient_email: "searchme-#{i}@example.com")
    end

    get source_events_path(@source, query: "searchme")
    assert_response :success
    assert_select "[data-event-row]", 50

    next_url = css_select("a[aria-label='Next']").first["href"]
    get next_url
    assert_response :success
    assert_select "[data-event-row]", 10
  end

  test "index paginates past the first page using the derived count" do
    message = messages(:welcome)
    60.times do |i|
      message.events.create!(source: @source, ses_message_id: message.ses_message_id, event_type: "Send",
        event_at: 1.hour.ago + i.seconds, recipient_email: "bulk-#{i}@example.com")
    end

    get source_events_path(@source)
    assert_response :success
    assert_select "[data-event-row]", 50

    next_url = css_select("a[aria-label='Next']").first["href"]
    get next_url
    assert_response :success
    assert_select "[data-event-row]", 13 # 60 created + 3 fixture events in the window
  end

  test "index with bounce subtype filter renders matching events" do
    message = messages(:welcome)
    message.events.create!(source: @source, ses_message_id: message.ses_message_id, event_type: "Bounce",
      bounce_type: "Permanent", event_at: 1.hour.ago, recipient_email: "bounced@example.com")

    get source_events_path(@source, event_types: [ "bounce" ], bounce_types: [ "permanent" ])

    assert_response :success
    assert_match "bounced@example.com", response.body
    assert_no_match "marc@example.com", response.body
  end

  test "index narrows bounces to one reason, shows it as a removable filter and explains each row" do
    message = messages(:welcome)
    message.events.create!(source: @source, ses_message_id: message.ses_message_id, event_type: "Bounce",
      bounce_type: "Permanent", bounce_subtype: "NoEmail", event_at: 1.hour.ago, recipient_email: "gone@example.com")
    message.events.create!(source: @source, ses_message_id: message.ses_message_id, event_type: "Bounce",
      bounce_type: "Permanent", bounce_subtype: "Suppressed", event_at: 1.hour.ago, recipient_email: "suppressed@example.com")

    get source_events_path(@source, event_types: [ "bounce" ], bounce_subtypes: [ "NoEmail" ])

    assert_response :success
    assert_select "[data-event-row]", 1
    assert_select "[data-event-row=bounce]", text: /Hard bounce.*gone@example\.com/m
    assert_select "[data-event-row] [data-event-detail]", text: "Address doesn't exist"
    assert_select "[data-bounce-filters] a[href=?]", source_events_path(@source, event_types: [ "bounce" ]), text: /address doesn't exist/
    assert_select "#events-filter-form input[type=hidden][name='bounce_subtypes[]'][value=NoEmail]"
  end

  test "each row links to its email" do
    get source_events_path(@source)

    assert_select "a[data-event-row][href=?]", source_message_path(@source, messages(:welcome)), minimum: 1
  end

  test "a filter that matches nothing says so, apart from a source with no events at all" do
    get source_events_path(@source, query: "nobody-by-this-name")
    assert_select "[data-empty=filtered]", text: /No events match/
    assert_select "[data-empty=filtered] a[href=?]", source_events_path(@source), text: "Clear filters"

    quiet = accounts(:instance).sources.create!(name: "Quiet")
    get source_events_path(quiet)
    assert_select "[data-empty=setup] a[href=?]", source_setup_path(quiet), text: "Continue setup"
  end

  test "index caches filter chip counts while rows stay live" do
    original_cache = Rails.cache
    Rails.cache = ActiveSupport::Cache::MemoryStore.new

    get source_events_path(@source)
    assert_select "input[name='event_types[]'][value=send] ~ span", text: /Sent\s*2/

    message = messages(:welcome)
    message.events.create!(source: @source, ses_message_id: message.ses_message_id, event_type: "Send",
      event_at: 1.hour.ago, recipient_email: "fresh@example.com")

    get source_events_path(@source)
    assert_response :success
    assert_match "fresh@example.com", response.body # rows are queried live
    assert_select "input[name='event_types[]'][value=send] ~ span", text: /Sent\s*2/ # counts come from cache
  ensure
    Rails.cache = original_cache
  end

  test "index with event type filter shows only matching events" do
    get source_events_path(@source, event_types: [ "delivery" ])

    assert_response :success
    assert_match "Delivered", response.body
    assert_no_match "john@example.com", response.body # john only has a send
  end

  test "index csv exports filtered events" do
    get source_events_path(@source, format: :csv, query: "marc")

    assert_response :success
    assert_match "marc@example.com", response.body
    assert_no_match "john@example.com", response.body
  end

  test "index csv exports only the source's own events" do
    get source_events_path(@source, format: :csv)

    assert_match "marc@example.com", response.body
    assert_no_match sources(:wip).events.first.recipient_email, response.body
  end

  test "index csv starts with a byte-order mark and the header row" do
    get source_events_path(@source, format: :csv)

    assert_equal "text/csv; charset=utf-8", response.headers["Content-Type"]
    assert_match(/attachment; filename="betalist-events-/, response.headers["Content-Disposition"])
    assert response.body.start_with?("\uFEFFEvent,Recipient,Subject,BounceType,Time\n")
  end

  test "index csv neutralises cells a spreadsheet would run as a formula" do
    messages(:welcome).update!(subject: "=HYPERLINK(\"https://evil.example\")")

    get source_events_path(@source, format: :csv)

    rows = CSV.parse(response.body.delete_prefix("\uFEFF"), headers: true)
    subjects = rows.map { |row| row["Subject"] }
    assert_includes subjects, "'=HYPERLINK(\"https://evil.example\")"
    assert subjects.none? { |subject| subject.to_s.start_with?("=") }
  end

  test "index lists newest first by default" do
    get source_events_path(@source)

    assert_response :success
    times = css_select("[data-event-row] time").map { |time| Time.iso8601(time["datetime"]) }
    assert_operator times.size, :>, 1
    assert_equal times.sort.reverse, times
    assert_select "a[data-sort=desc][href*='sort=asc']"
  end

  test "index lists oldest first with sort=asc and keeps it across filters" do
    get source_events_path(@source, sort: "asc")

    assert_response :success
    times = css_select("[data-event-row] time").map { |time| Time.iso8601(time["datetime"]) }
    assert_operator times.size, :>, 1
    assert_equal times.sort, times
    assert_select "a[data-sort=asc]:not([href*='sort='])"
    assert_select "#events-filter-form input[type=hidden][name=sort][value=asc]"
  end
end
