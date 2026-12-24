require "test_helper"

class EventsHelperTest < ActionView::TestCase
  include SourcesHelper

  test "event_label names bounces by how final they are" do
    assert_equal "Hard bounce", event_label(Event.new(event_type: "Bounce", bounce_type: "Permanent"))
    assert_equal "Soft bounce", event_label(Event.new(event_type: "Bounce", bounce_type: "Transient"))
    assert_equal "Bounced", event_label(Event.new(event_type: "Bounce", bounce_type: "Undetermined"))
    assert_equal "Delivered", event_label(Event.new(event_type: "Delivery"))
    assert_equal "Rendering failed", event_label(Event.new(event_type: "RenderingFailure"))
  end

  test "event_detail is the reason something failed, or the link that was clicked" do
    assert_equal "Address doesn't exist", event_detail(Event.new(event_type: "Bounce", bounce_type: "Permanent", bounce_subtype: "NoEmail"))
    assert_equal "Mailbox full", event_detail(Event.new(event_type: "DeliveryDelay", event_data: { "delayType" => "MailboxFull" }))
    assert_equal "Abuse", event_detail(Event.new(event_type: "Complaint", event_data: { "complaintFeedbackType" => "abuse" }))
    assert_equal "example.com/pricing", event_detail(Event.new(event_type: "Click", event_data: { "link" => "https://example.com/pricing" }))
    assert_nil event_detail(Event.new(event_type: "Delivery"))
    assert_nil event_detail(Event.new(event_type: "Click", event_data: {}))
  end

  test "event_guidance says what to do about a problem, and nothing for events that need no action" do
    assert_match "Remove it from your list", event_guidance(Event.new(event_type: "Bounce", bounce_type: "Permanent", bounce_subtype: "NoEmail"))
    assert_match "mailbox is full", event_guidance(Event.new(event_type: "Bounce", bounce_type: "Transient", bounce_subtype: "MailboxFull"))
    assert_match "marked this email as spam", event_guidance(Event.new(event_type: "Complaint"))
    assert_nil event_guidance(Event.new(event_type: "Bounce", bounce_type: "Undetermined", bounce_subtype: "Undetermined"))
    assert_nil event_guidance(Event.new(event_type: "Delivery"))
  end

  test "guidance stays free of em dashes" do
    copy = EventsHelper::BOUNCE_GUIDANCE.values + EventsHelper::EVENT_GUIDANCE.values

    assert copy.none? { |sentence| sentence.include?("\u2014") }
  end
end
