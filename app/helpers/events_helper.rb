module EventsHelper
  # The filter chips above an event list, in the order an email lives.
  EVENT_TYPE_FILTERS = {
    "send" => "Sent",
    "delivery" => "Delivered",
    "bounce" => "Bounced",
    "complaint" => "Complained",
    "open" => "Opened",
    "click" => "Clicked",
    "delivery_delay" => "Delayed",
    "reject" => "Rejected"
  }.freeze

  # Chips for these only show when the period has such events: an email
  # tool that always offers "Rejected 0" is offering noise.
  RARE_EVENT_TYPES = %w[delivery_delay reject].freeze

  EVENT_LABELS = {
    "send" => "Sent",
    "delivery" => "Delivered",
    "complaint" => "Complained",
    "reject" => "Rejected",
    "delivery_delay" => "Delayed",
    "rendering_failure" => "Rendering failed",
    "subscription" => "Subscription",
    "open" => "Opened",
    "click" => "Clicked"
  }.freeze

  # One dot color per kind of event. Only what went wrong gets colored text
  # as well, so problems are what the eye lands on in a long list.
  EVENT_DOT_CLASSES = {
    "send" => "bg-ink-4",
    "delivery" => "bg-success",
    "open" => "bg-info",
    "click" => "bg-violet-500",
    "delivery_delay" => "bg-warning",
    "subscription" => "bg-ink-4"
  }.freeze

  PROBLEM_EVENT_TYPES = %w[bounce complaint reject rendering_failure].freeze

  # What an event means for the sender and what to do about it, for the
  # events that call for a decision. Each line restates the SES documentation
  # for that bounce subtype or event type; none adds a claim of its own.
  BOUNCE_GUIDANCE = {
    %w[Permanent General] => "The recipient's email provider rejected this permanently without saying why. Remove the address from your list.",
    %w[Permanent NoEmail] => "The recipient's email provider says this address does not exist. Remove it from your list.",
    %w[Permanent Suppressed] => "SES did not try to deliver this: the address is on its suppression list because it recently hard bounced. Remove it from your list.",
    %w[Permanent OnAccountSuppressionList] => "SES did not send this: the address is on your account's suppression list. Take it off that list in SES if the address works again.",
    %w[Transient General] => "The recipient's email provider could not accept this email for now. A later email may get through.",
    %w[Transient MailboxFull] => "The recipient's mailbox is full. A later email may get through once they make room.",
    %w[Transient MessageTooLarge] => "The email was larger than the recipient's email provider accepts. A smaller one may get through.",
    %w[Transient ContentRejected] => "The recipient's email provider does not allow something in this email's content. Changing the content may get it through.",
    %w[Transient AttachmentRejected] => "The recipient's email provider refused an attachment, for example because of its file type or size."
  }.freeze

  EVENT_GUIDANCE = {
    "complaint" => "The recipient marked this email as spam. Stop sending to this address.",
    "delivery_delay" => "SES could not deliver this yet and keeps trying. A delivery or a bounce follows.",
    "reject" => "SES accepted this email, found a virus in it and did not try to deliver it.",
    "rendering_failure" => "SES did not send this email because its template could not be rendered, usually because template data was missing or did not match."
  }.freeze

  def event_label(event)
    return event_bounce_label(event) if event.event_type == "bounce"

    EVENT_LABELS.fetch(event.event_type) { event.event_type.humanize }
  end

  def event_dot_class(event_type)
    EVENT_DOT_CLASSES.fetch(event_type, "bg-danger")
  end

  def event_text_class(event)
    if event_problem?(event)
      "text-danger-ink"
    elsif event.event_type == "delivery_delay"
      "text-warning-ink"
    end
  end

  def event_problem?(event)
    PROBLEM_EVENT_TYPES.include?(event.event_type)
  end

  # Human wording of Event#reason: bounce subtypes share the dashboard's
  # labels, the other SES codes (MailboxFull, SpamDetected, abuse…) read fine
  # once humanized.
  def event_reason_label(event)
    reason = event.reason
    return if reason.blank?

    case event.event_type
    when "bounce" then bounce_reason_label(reason)
    when "delivery_delay", "complaint" then reason.underscore.humanize
    else reason
    end
  end

  # The one detail worth a glance in a list row: why it failed, or which
  # link was clicked.
  def event_detail(event)
    if event.event_type == "click"
      event.event_data["link"].to_s.sub(%r{\Ahttps?://}, "").presence
    elsif event_problem?(event) || event.event_type == "delivery_delay"
      event_reason_label(event)
    end
  end

  def event_guidance(event)
    if event.event_type == "bounce"
      BOUNCE_GUIDANCE[[ event.bounce_type, event.bounce_subtype ]]
    else
      EVENT_GUIDANCE[event.event_type]
    end
  end

  private

  def event_bounce_label(event)
    case event.bounce_type
    when "Permanent" then "Hard bounce"
    when "Transient" then "Soft bounce"
    else "Bounced"
    end
  end
end
