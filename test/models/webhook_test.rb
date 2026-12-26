require "test_helper"

class WebhookTest < ActiveSupport::TestCase
  test "delete_orphaned removes old webhooks whose events are gone" do
    orphan = create_webhook("orphan", created_at: 2.days.ago)

    assert_difference -> { Webhook.count }, -1 do
      Webhook.delete_orphaned
    end
    assert_not Webhook.exists?(orphan.id)
  end

  test "delete_orphaned keeps webhooks that still have events" do
    webhook = create_webhook("with-events", created_at: 2.days.ago)
    events(:welcome_delivery).update!(webhook: webhook)

    assert_no_difference -> { Webhook.count } do
      Webhook.delete_orphaned
    end
  end

  test "delete_orphaned keeps recent webhooks that SNS could still redeliver" do
    create_webhook("recent", created_at: 1.hour.ago)

    assert_no_difference -> { Webhook.count } do
      Webhook.delete_orphaned
    end
  end

  test "delete_orphaned keeps webhooks that failed to process" do
    create_webhook("unprocessed", created_at: 2.days.ago, processed_at: nil)

    assert_no_difference -> { Webhook.count } do
      Webhook.delete_orphaned
    end
  end

  test "an ignored delivery leaves the shared notification for the message's owner" do
    owner = sources(:betalist)
    other = Account.create!(name: "Other", approved_at: Time.current).sources.create!(name: "Other")
    Webhook.process(notification("send", "Send"), source: owner)
    bounce = notification("bounce", "Bounce", "bounce" => { "bounceType" => "Permanent",
      "timestamp" => "2024-01-01T12:00:00.000Z", "bouncedRecipients" => [ { "emailAddress" => "r@example.com" } ] })

    Webhook.process(bounce, source: other)
    assert_not Webhook.exists?(sns_message_id: "bounce")

    Webhook.process(bounce, source: owner)
    assert_equal 1, owner.events.event_type_bounce.where(ses_message_id: "msg-topic").count
  end

  private

  def notification(sns_message_id, event_type, details = {})
    mail = { "messageId" => "msg-topic", "timestamp" => "2024-01-01T10:00:00.000Z", "source" => "s@example.com", "destination" => [ "r@example.com" ] }
    { "Type" => "Notification", "MessageId" => sns_message_id, "Timestamp" => "2024-01-01T10:00:00.000Z",
      "Message" => { "eventType" => event_type, "mail" => mail }.merge(details).to_json }
  end

  def create_webhook(sns_message_id, created_at:, processed_at: created_at)
    Webhook.create!(
      sns_message_id: sns_message_id,
      sns_type: "Notification",
      sns_timestamp: created_at,
      raw_payload: { "MessageId" => sns_message_id },
      created_at: created_at,
      processed_at: processed_at
    )
  end
end
