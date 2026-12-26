module Event::SnsIngestible
  extend ActiveSupport::Concern

  # SES accepts at most 50 recipients per message (100 through Mail Manager),
  # and neither quota can be raised.
  MAX_RECIPIENTS = 100

  class_methods do
    # Returns the events, or nil when the source may not add to this message.
    def ingest(event_payload, source:, webhook: nil)
      message = Message.find_or_create_from_event_payload(event_payload, source: source)

      # Message IDs come from the notification, so a publisher can name another
      # account's message. Its events must not attach to that message.
      unless message.source.account_id == source.account_id
        Rails.logger.warn("Ignored event for source #{source.id}: message #{message.id} belongs to another account")
        return
      end

      event_at = event_payload.timestamp

      events = event_payload.recipients.uniq.first(MAX_RECIPIENTS).map do |recipient_email|
        create_or_find_by!(
          ses_message_id: event_payload.message_id,
          event_type: event_payload.event_type,
          recipient_email: recipient_email,
          event_at: event_at
        ) do |event|
          event.message = message
          event.source = source
          event.webhook = webhook
          event.event_data = event_payload.event_data
          if event_payload.event_type == "Bounce"
            event.bounce_type = event_payload.event_data["bounceType"]
            event.bounce_subtype = event_payload.event_data["bounceSubType"]
          end
        end
      end

      # On every ingest, not only when events were created: a crash between
      # creating the events and stamping leaves the webhook unprocessed, and
      # the SNS retry then finds the events instead of creating them.
      source.record_first_event(event_at)

      events
    end
  end
end
