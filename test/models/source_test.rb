require "test_helper"

class SourceTest < ActiveSupport::TestCase
  test "destroying a source hands its events on another source's message to that source" do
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
    assert_equal sources(:betalist), shared_event.reload.source
  end

  test "destroying an account destroys sources with events on each other's messages" do
    account = Account.create!(name: "Shared topic")
    first, second = %w[First Second].map { |name| account.sources.create!(name: name) }
    [ [ first, second ], [ second, first ] ].each do |owner, recorder|
      message = owner.messages.create!(ses_message_id: SecureRandom.uuid, sent_at: Time.current)
      message.events.create!(source: recorder, ses_message_id: message.ses_message_id,
        event_type: "Open", recipient_email: "marc@example.com", event_at: Time.current)
    end

    account.destroy!

    assert_empty Source.where(id: [ first.id, second.id ])
    assert_empty Event.where(source_id: [ first.id, second.id ])
  end
end
