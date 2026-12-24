require "test_helper"

class EventFilterableTest < ActiveSupport::TestCase
  test "total_count_from sums all types when no event type filter" do
    counts = { event_types: { "send" => 3, "delivery" => 2, "bounce" => 1 } }

    assert_equal 6, Event.total_count_from(counts, {})
  end

  test "total_count_from sums only the selected event types" do
    counts = { event_types: { "send" => 3, "delivery" => 2, "bounce" => 1 } }

    assert_equal 4, Event.total_count_from(counts, { event_types: [ "send", "bounce", "" ] })
  end

  test "total_count_from ignores selected types with no events" do
    counts = { event_types: { "send" => 3 } }

    assert_equal 3, Event.total_count_from(counts, { event_types: [ "send", "click" ] })
  end

  test "total_count_from is nil when bounce subtypes are filtered" do
    counts = { event_types: { "send" => 3, "bounce" => 2 } }

    assert_nil Event.total_count_from(counts, { event_types: [ "bounce" ], bounce_types: [ "permanent" ] })
  end

  test "total_count_from is nil when bounce reasons are filtered" do
    counts = { event_types: { "send" => 3, "bounce" => 2 } }

    assert_nil Event.total_count_from(counts, { event_types: [ "bounce" ], bounce_subtypes: [ "NoEmail" ] })
  end

  test "filter_by_params narrows bounces by reason, alone or within a bounce type, and leaves other types alone" do
    source = sources(:betalist)
    message = messages(:welcome)
    bounce = ->(recipient, type, subtype) {
      message.events.create!(source: source, ses_message_id: message.ses_message_id, event_type: "Bounce",
        event_at: 1.hour.ago, recipient_email: recipient, bounce_type: type, bounce_subtype: subtype)
    }
    bounce.call("gone@example.com", "Permanent", "NoEmail")
    bounce.call("hard-general@example.com", "Permanent", "General")
    bounce.call("soft-general@example.com", "Transient", "General")

    recipients = ->(params) { source.events.filter_by_params(params).order(:recipient_email).pluck(:recipient_email).uniq }

    assert_equal [ "gone@example.com" ], recipients.call(event_types: [ "bounce" ], bounce_subtypes: [ "NoEmail" ])
    assert_equal [ "hard-general@example.com", "soft-general@example.com" ], recipients.call(event_types: [ "bounce" ], bounce_subtypes: [ "General" ])
    assert_equal [ "hard-general@example.com" ], recipients.call(event_types: [ "bounce" ], bounce_types: [ "permanent" ], bounce_subtypes: [ "General" ])
    assert_equal [ "gone@example.com", "marc@example.com" ], recipients.call(event_types: [ "bounce", "delivery" ], bounce_subtypes: [ "NoEmail" ])
    assert_equal 3, source.events.filter_by_params(event_types: [ "bounce" ], bounce_subtypes: [ "" ]).count
  end

  test "normalized_date_range_preset keeps known presets and custom" do
    assert_equal "last_7_days", Event.normalized_date_range_preset({ date_range: "last_7_days" })
    assert_equal "custom", Event.normalized_date_range_preset({ date_range: "custom" })
  end

  test "normalized_date_range_preset falls back to last 30 days for unknown values" do
    assert_equal "last_30_days", Event.normalized_date_range_preset({})
    assert_equal "last_30_days", Event.normalized_date_range_preset({ date_range: "cache-busting-junk" })
  end

  test "date_range_from_params treats unknown presets as last 30 days, not all time" do
    from, to = Event.date_range_from_params({ date_range: "cache-busting-junk" })

    assert_in_delta 30.days.ago.beginning_of_day, from, 1.second
    assert_in_delta Time.current.end_of_day, to, 1.second
  end

  test "date_range_from_params keeps all_time unbounded" do
    assert_equal [ nil, nil ], Event.date_range_from_params({ date_range: "all_time" })
  end
end
