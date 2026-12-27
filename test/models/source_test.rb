require "test_helper"

class SourceTest < ActiveSupport::TestCase
  test "destroying a source keeps its events on another source's message" do
    source = sources(:wip)
    message = messages(:welcome)
    own_event = events(:recent_notification_send)
    shared_event = message.events.create!(
      source: source,
      ses_message_id: message.ses_message_id,
      event_type: "Open",
      recipient_email: "marc@example.com",
      event_at: Time.current
    )

    source.destroy!

    assert_not Event.exists?(own_event.id)
    assert_nil shared_event.reload.source_id
    assert_equal message, shared_event.message
  end
end
