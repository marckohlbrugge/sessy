require "test_helper"

class SourcesControllerTest < ActionDispatch::IntegrationTest
  setup do
    sign_in_to accounts(:instance)
  end

  # Characterizes the dashboard numbers so the stats extraction provably
  # preserves behavior: 4 sends, 3 deliveries, 2 bounces (Permanent +
  # Transient), 1 complaint, 2 opens by one recipient on one message
  # (1 unique), 1 click.
  test "dashboard renders counts, rates, unique opens, and bounce breakdown" do
    source = accounts(:instance).sources.create!(name: "Charted", first_event_at: 3.days.ago)
    message = source.messages.create!(ses_message_id: SecureRandom.uuid, subject: "Hello", sent_at: 2.days.ago)

    record = ->(type, recipient, at, bounce_type: nil, bounce_subtype: nil) {
      message.events.create!(source: source, ses_message_id: message.ses_message_id, event_type: type,
        event_at: at, recipient_email: recipient, bounce_type: bounce_type, bounce_subtype: bounce_subtype)
    }

    4.times { |i| record.call("Send", "r#{i}@example.com", 2.days.ago + i.minutes) }
    3.times { |i| record.call("Delivery", "r#{i}@example.com", 2.days.ago + (10 + i).minutes) }
    record.call("Bounce", "r3@example.com", 2.days.ago + 20.minutes, bounce_type: "Permanent", bounce_subtype: "General")
    record.call("Bounce", "r2@example.com", 2.days.ago + 21.minutes, bounce_type: "Transient", bounce_subtype: "MailboxFull")
    record.call("Complaint", "r1@example.com", 2.days.ago + 22.minutes)
    record.call("Open", "r0@example.com", 1.day.ago)
    record.call("Open", "r0@example.com", 1.day.ago + 5.minutes)
    record.call("Click", "r0@example.com", 1.day.ago + 6.minutes)

    get source_path(source)

    assert_response :success
    assert_select "[data-stat=sent] dd", text: "4"
    assert_select "[data-stat=delivered] dd", text: "3"
    assert_select "[data-stat=bounce] dd", text: "50.0%"     # 2 bounces / 4 sends
    assert_select "[data-stat=bounce] dd", text: "2 bounced"
    assert_select "[data-stat=opened] dd", text: "25.0%"     # 1 unique open / 4 sends
    assert_select "[data-stat=opened] dd", text: "1 unique, 2 total"
    assert_select "[data-stat=clicked] dd", text: "25.0%"    # 1 unique click / 4 sends
    assert_select "h3", text: /Hard bounces\s*1/
    assert_select "h3", text: /Soft bounces\s*1/
    assert_select "li", text: /Mailbox full\s*1/
    assert_select "li", text: /General\s*1/
    assert_select "[data-repeat-bouncers]", count: 0 # nobody bounced twice
  end

  test "dashboard links each bounce reason to its events in Activity" do
    source = accounts(:instance).sources.create!(name: "Reasons", first_event_at: 3.days.ago)
    message = source.messages.create!(ses_message_id: SecureRandom.uuid, subject: "Hello", sent_at: 2.days.ago)
    message.events.create!(source: source, ses_message_id: message.ses_message_id, event_type: "Bounce",
      event_at: 2.days.ago, recipient_email: "gone@example.com", bounce_type: "Permanent", bounce_subtype: "NoEmail")

    get source_path(source)

    assert_select "[data-bounce-reasons] a[href=?]",
      source_events_path(source, event_types: [ "bounce" ], date_range: "last_30_days", bounce_types: [ "permanent" ], bounce_subtypes: [ "NoEmail" ]),
      text: /Address doesn't exist\s*1/
  end

  test "dashboard hides the open and click tiles when nothing was tracked" do
    source = accounts(:instance).sources.create!(name: "Untracked", first_event_at: 3.days.ago)
    message = source.messages.create!(ses_message_id: SecureRandom.uuid, subject: "Hello", sent_at: 2.days.ago)
    message.events.create!(source: source, ses_message_id: message.ses_message_id, event_type: "Send",
      event_at: 2.days.ago, recipient_email: "r@example.com")

    get source_path(source)

    assert_select "[data-stat=sent]"
    assert_select "[data-stat=opened]", count: 0
    assert_select "[data-stat=clicked]", count: 0
    assert_match "open and click tracking", response.body
  end

  test "dashboard covers the chosen period and ignores an unknown one" do
    source = accounts(:instance).sources.create!(name: "Periods", first_event_at: 80.days.ago)
    message = source.messages.create!(ses_message_id: SecureRandom.uuid, subject: "Hello", sent_at: 50.days.ago)
    message.events.create!(source: source, ses_message_id: message.ses_message_id, event_type: "Send",
      event_at: 50.days.ago, recipient_email: "r@example.com")

    get source_path(source)
    assert_match "No email in the last 30 days", response.body

    get source_path(source, date_range: "last_90_days")
    assert_select "[data-stat=sent] dd", text: "1"
    assert_select "nav[aria-label=Period] a[aria-current=true]", text: "90 days"

    get source_path(source, date_range: "all_time")
    assert_select "nav[aria-label=Period] a[aria-current=true]", text: "30 days"
  end

  test "dashboard lists repeat bouncers linking to their bounce activity" do
    source = accounts(:instance).sources.create!(name: "Drip", first_event_at: 3.days.ago)
    message = source.messages.create!(ses_message_id: SecureRandom.uuid, subject: "Hello", sent_at: 2.days.ago)
    3.times do |i|
      message.events.create!(source: source, ses_message_id: message.ses_message_id, event_type: "Bounce",
        event_at: 2.days.ago + i.hours, recipient_email: "full@example.com", bounce_type: "Transient", bounce_subtype: "MailboxFull")
    end
    message.events.create!(source: source, ses_message_id: message.ses_message_id, event_type: "Bounce",
      event_at: 1.day.ago, recipient_email: "once@example.com", bounce_type: "Permanent", bounce_subtype: "General")

    get source_path(source)

    assert_response :success
    assert_select "[data-repeat-bouncers] h2", text: "Repeat bouncers"
    assert_select "li", text: /full@example\.com\s*3 bounces/
    assert_select "a[href=?]", source_events_path(source, query: "full@example.com", event_types: [ "bounce" ])
    assert_select "li", text: /once@example\.com/, count: 0
  end

  test "dashboard frames bounce and complaint rates against AWS thresholds" do
    source = accounts(:instance).sources.create!(name: "Healthy", first_event_at: 3.days.ago)
    message = source.messages.create!(ses_message_id: SecureRandom.uuid, subject: "Hello", sent_at: 2.days.ago)
    100.times do |i|
      message.events.create!(source: source, ses_message_id: message.ses_message_id, event_type: "Send",
        event_at: 2.days.ago, recipient_email: "r#{i}@example.com")
    end
    message.events.create!(source: source, ses_message_id: message.ses_message_id, event_type: "Bounce",
      event_at: 2.days.ago, recipient_email: "r0@example.com", bounce_type: "Permanent")

    get source_path(source)

    assert_response :success
    assert_match "AWS reviews at 5%, may pause at 10%", response.body
    assert_match "AWS reviews at 0.1%, may pause at 0.5%", response.body
    assert_select "[role=meter][aria-valuenow='1.0'][aria-valuemax='10.0']"
  end

  test "dashboard flags a rate above the AWS review level" do
    source = accounts(:instance).sources.create!(name: "Bouncy", first_event_at: 3.days.ago)
    message = source.messages.create!(ses_message_id: SecureRandom.uuid, subject: "Hello", sent_at: 2.days.ago)
    10.times do |i|
      message.events.create!(source: source, ses_message_id: message.ses_message_id, event_type: "Send",
        event_at: 2.days.ago, recipient_email: "r#{i}@example.com")
    end
    message.events.create!(source: source, ses_message_id: message.ses_message_id, event_type: "Bounce",
      event_at: 2.days.ago, recipient_email: "r0@example.com", bounce_type: "Permanent")

    get source_path(source)

    assert_select "[data-attention]", text: /Bounce rate is 10\.0%\.\s+Above the 10% where AWS may pause sending/
    assert_select "[data-attention] a[href=?]", source_events_path(source, event_types: [ "bounce" ], date_range: "last_30_days")
  end

  test "index shows bounce and complaint rates with the AWS thresholds" do
    source = accounts(:instance).sources.create!(name: "Listed", first_event_at: 3.days.ago)
    message = source.messages.create!(ses_message_id: SecureRandom.uuid, subject: "Hello", sent_at: 2.days.ago)
    message.events.create!(source: source, ses_message_id: message.ses_message_id, event_type: "Send",
      event_at: 2.days.ago, recipient_email: "r0@example.com")

    get sources_path

    assert_response :success
    assert_select "div", text: "Complaint rate"
    assert_match "AWS reviews an account at a 5% bounce or 0.1% complaint rate and may pause its sending at 10% or 0.5%.", response.body
    assert_select "a[data-source-row='#{source.id}'][href=?]", source_path(source) do
      assert_select "[role=meter][aria-valuemax='0.5']"
    end
    assert_select "[data-attention]", count: 0
  end

  test "index calls out a source above an AWS threshold and links to what bounced" do
    source = accounts(:instance).sources.create!(name: "Bouncy", first_event_at: 3.days.ago)
    message = source.messages.create!(ses_message_id: SecureRandom.uuid, subject: "Hello", sent_at: 2.days.ago)
    10.times do |i|
      message.events.create!(source: source, ses_message_id: message.ses_message_id, event_type: "Send",
        event_at: 2.days.ago, recipient_email: "r#{i}@example.com")
    end
    message.events.create!(source: source, ses_message_id: message.ses_message_id, event_type: "Bounce",
      event_at: 2.days.ago, recipient_email: "r0@example.com", bounce_type: "Permanent")

    get sources_path

    assert_select "[data-attention] li", count: 1, text: /Bouncy has a 10\.0% bounce rate/
    assert_select "[data-attention] a[href=?]", source_events_path(source, event_types: [ "bounce" ])
  end

  test "index sends a source that is still being set up to its setup guide" do
    source = accounts(:instance).sources.create!(name: "Half done", subscribed_at: 1.hour.ago)

    get sources_path

    assert_select "a[data-source-row='#{source.id}']", text: /Waiting for the first email.*Continue setup/m
    assert_select "a[data-source-row='#{source.id}'] [role=meter]", count: 0
  end

  test "index without sources is the first step: naming one" do
    accounts(:instance).sources.destroy_all

    get sources_path

    assert_response :success
    assert_select "h1", text: "See what happens to every email you send"
    assert_select "form[action=?] input[name='source[name]'][required]", sources_path
  end

  test "creating a source goes straight to its setup guide" do
    assert_difference -> { accounts(:instance).sources.count }, 1 do
      post sources_path, params: { source: { name: "Fresh app", color: "green" } }
    end

    assert_redirected_to source_setup_path(accounts(:instance).sources.find_by!(name: "Fresh app"))
  end

  test "creating a source without a name shows the error on the form" do
    assert_no_difference -> { Source.count } do
      post sources_path, params: { source: { name: "" } }
    end

    assert_response :unprocessable_entity
    assert_select "[role=alert]", text: /Name can't be blank/
  end

  test "saving settings stays on Settings and confirms it" do
    source = sources(:betalist)

    patch source_path(source), params: { source: { name: "BetaList app", retention_days: 90 } }

    assert_redirected_to edit_source_path(source)
    follow_redirect!
    assert_select "[role=status]", text: /Changes saved/
    assert_select "input[name='source[name]'][value='BetaList app']"
    assert_equal 90, source.reload.retention_days
  end

  test "settings show how the source is connected" do
    source = sources(:betalist)

    get edit_source_path(source)

    assert_response :success
    assert_select "[data-connection]" do
      assert_select "dd", text: /#{source.config_set_name}/
      assert_select "dd", text: /#{Regexp.escape(webhook_url(source_token: source.token))}/
      assert_select "a[href=?]", source_setup_path(source), text: "Setup guide"
    end
  end

  test "a source with no events in the period says so and offers a way on" do
    source = accounts(:instance).sources.create!(name: "Empty", first_event_at: 90.days.ago)

    get source_path(source)

    assert_response :success
    assert_select "p", text: "No email in the last 30 days"
    assert_select "[data-stats]", count: 0
    assert_select "a[href=?]", source_events_path(source, date_range: "all_time")
  end

  test "overview follows the recorded first event, not live messages: until then a source's home is its setup guide" do
    source = accounts(:instance).sources.create!(name: "Quiet")

    get source_path(source)
    assert_redirected_to source_setup_path(source)

    source.update!(subscribed_at: Time.current)
    get source_path(source)
    assert_redirected_to source_setup_path(source)

    source.update!(first_event_at: 1.day.ago)
    get source_path(source)
    assert_response :success
    assert_equal 0, source.messages.count
    assert_select "nav a[aria-current=page]", text: "Overview"
    assert_select "nav a", text: "Setup", count: 0
  end

  test "tabs are Setup and Settings until the first event, then Overview, Activity and Settings" do
    source = accounts(:instance).sources.create!(name: "Tabbed")

    get edit_source_path(source)
    assert_equal %w[Setup Settings], css_select("nav[aria-label='Tabbed'] a").map { |tab| tab.text.strip }

    source.update!(first_event_at: 1.day.ago)
    get edit_source_path(source)
    assert_equal %w[Overview Activity Settings], css_select("nav[aria-label='Tabbed'] a").map { |tab| tab.text.strip }
    assert_select "nav[aria-label='Tabbed'] a[aria-current=page]", text: "Settings"
  end
end
