module SourcesHelper
  def config_set_name(source)
    source.config_set_name
  end

  def sns_topic_name(source)
    source.sns_topic_name
  end

  def launch_stack_url(source)
    source.launch_stack_url(webhook_url: webhook_url(source_token: source.token))
  end

  # CLI snippets show the chosen region, or the same placeholder the agent
  # prompt uses until one is picked.
  def ses_region(source)
    source.aws_region_known? ? source.aws_region : "<region-code>"
  end

  def ses_region_options
    Source::SES_REGIONS.map { |code, label| [ "#{label} (#{code})", code ] }
  end

  def reputation_caption(rate)
    case rate.status
    when :pause
      "Above the #{threshold_percentage(rate.pause_at)} where AWS may pause sending"
    when :review
      "Above the #{threshold_percentage(rate.review_at)} where AWS reviews accounts"
    else
      "AWS reviews at #{threshold_percentage(rate.review_at)}, may pause at #{threshold_percentage(rate.pause_at)}"
    end
  end

  def reputation_explanation(rate)
    "AWS puts an account under review at a #{threshold_percentage(rate.review_at)} #{rate.kind} rate " \
      "and may pause its sending at #{threshold_percentage(rate.pause_at)}, measured across the whole account."
  end

  def reputation_thresholds_summary
    bounce, complaint = ReputationRate::THRESHOLDS.values_at(:bounce, :complaint)

    "AWS reviews an account at a #{threshold_percentage(bounce[:review])} bounce or " \
      "#{threshold_percentage(complaint[:review])} complaint rate and may pause its sending at " \
      "#{threshold_percentage(bounce[:pause])} or #{threshold_percentage(complaint[:pause])}."
  end

  # Review level reads as a warning, pause level as an error: two steps, so a
  # source that is merely close to trouble doesn't look like one in it.
  def reputation_text_class(rate, ok: "")
    { ok: ok, review: "text-warning-ink", pause: "text-danger-ink" }.fetch(rate.status)
  end

  def reputation_fill_class(rate)
    { ok: "bg-ink-3", review: "bg-warning", pause: "bg-danger" }.fetch(rate.status)
  end

  # The reputation rates of a source that are at or above an AWS threshold,
  # worst first: what the sources index calls out above the list.
  def reputation_problems(stats)
    rates = []
    rates << ReputationRate.new(:bounce, stats[:bounce_rate]) if stats[:bounce_rate]
    rates << ReputationRate.new(:complaint, stats[:complaint_rate]) if stats[:complaint_rate]
    rates.reject(&:ok?).sort_by { |rate| rate.status == :pause ? 0 : 1 }
  end

  # One bar per day, scaled to the busiest day. Decoration next to the number
  # it explains, so it is hidden from assistive technology.
  def sparkline(values, **options)
    peak = [ values.max.to_i, 1 ].max
    height = 20
    bars = values.each_with_index.map do |value, index|
      bar = value.zero? ? 1 : [ (value.to_f / peak * height).round(1), 2 ].max
      tag.rect(x: index * 3, y: (height - bar).round(1), width: 2, height: bar, rx: 0.5)
    end

    tag.svg(safe_join(bars), viewBox: "0 0 #{values.size * 3 - 1} #{height}", preserveAspectRatio: "none", "aria-hidden": true,
      class: class_names("fill-ink-4", options[:class]))
  end

  def threshold_percentage(percent)
    number_to_percentage(percent, strip_insignificant_zeros: true)
  end

  def bounce_group_label(bounce_type)
    { "Permanent" => "Hard bounces", "Transient" => "Soft bounces" }.fetch(bounce_type, bounce_type)
  end

  # SES bounceSubType values, worded for someone who hasn't read the SES docs.
  # "General" stays as is: SES uses it when the receiving server gave no
  # specific reason, so there is nothing more honest to call it.
  BOUNCE_REASON_LABELS = {
    "General" => "General",
    "NoEmail" => "Address doesn't exist",
    "Suppressed" => "On SES global suppression list",
    "OnAccountSuppressionList" => "On account suppression list",
    "MailboxFull" => "Mailbox full",
    "MessageTooLarge" => "Message too large",
    "ContentRejected" => "Content rejected",
    "AttachmentRejected" => "Attachment rejected",
    "Undetermined" => "Undetermined"
  }.freeze

  def bounce_reason_label(subtype)
    return "Unknown" if subtype.blank?

    BOUNCE_REASON_LABELS.fetch(subtype) { subtype.underscore.humanize }
  end

  # The subtype rows under one hard/soft bounce row, largest first.
  def bounce_reasons_for(bounce_reasons, bounce_type)
    bounce_reasons.select { |(type, _), _| type == bounce_type }
      .map { |(_, subtype), count| [ subtype, count ] }
      .sort_by { |_, count| -count }
  end
end
