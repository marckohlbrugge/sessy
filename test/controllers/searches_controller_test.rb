require "test_helper"

class SearchesControllerTest < ActionDispatch::IntegrationTest
  setup do
    sign_in_to accounts(:instance)
  end

  test "without a query it explains what can be searched" do
    get search_path

    assert_response :success
    assert_select "[data-empty=prompt]"
    assert_select "input[name=q][autofocus]"
    assert_select "[data-event-row]", count: 0
  end

  test "finds events in every source of the account and names the source of each" do
    message = messages(:recent_notification)
    message.events.create!(source: sources(:wip), ses_message_id: message.ses_message_id, event_type: "Delivery",
      event_at: 1.hour.ago, recipient_email: "marc@example.com")

    get search_path(q: "marc@example.com")

    assert_response :success
    assert_select "[data-event-row]", 3 # welcome send and delivery on BetaList, one delivery on WIP
    assert_select "[data-event-row]", text: /BetaList/, count: 2
    assert_select "a[data-event-row][href=?]", source_message_path(sources(:wip), message), text: /WIP/
    assert_no_match "john@example.com", response.body
  end

  test "matches subjects too" do
    get search_path(q: "Weekly Startup")

    assert_select "[data-event-row]", 1
    assert_match "john@example.com", response.body
  end

  test "searches the last 30 days unless told otherwise" do
    get search_path(q: "jane@example.com")
    assert_select "[data-event-row]", count: 0
    assert_select "[data-empty=filtered] a[href=?]", search_path(q: "jane@example.com", date_range: "all_time")

    get search_path(q: "jane@example.com", date_range: "all_time")
    assert_select "[data-event-row]", 1
  end

  test "a pasted SES message id opens that email" do
    message = messages(:weekly_digest)

    get search_path(q: " #{message.ses_message_id} ")

    assert_redirected_to source_message_path(message.source, message)
  end

  test "another account's email is never found" do
    other = Account.create!(name: "Other", approved_at: Time.current)
    source = other.sources.create!(name: "Theirs", first_event_at: 1.day.ago)
    message = source.messages.create!(ses_message_id: "other-account-message", subject: "Private subject", sent_at: 1.hour.ago)
    message.events.create!(source: source, ses_message_id: message.ses_message_id, event_type: "Send",
      event_at: 1.hour.ago, recipient_email: "private@example.com")

    get search_path(q: "private@example.com")
    assert_select "[data-event-row]", count: 0

    get search_path(q: "Private subject")
    assert_select "[data-event-row]", count: 0

    get search_path(q: "other-account-message")
    assert_response :success
    assert_select "[data-event-row]", count: 0
  end

  test "results page past the first 50" do
    message = messages(:welcome)
    60.times do |i|
      message.events.create!(source: sources(:betalist), ses_message_id: message.ses_message_id, event_type: "Send",
        event_at: 1.hour.ago + i.seconds, recipient_email: "findme-#{i}@example.com")
    end

    get search_path(q: "findme")
    assert_select "[data-event-row]", 50

    get css_select("a[aria-label='Next']").first["href"]
    assert_select "[data-event-row]", 10
  end
end
