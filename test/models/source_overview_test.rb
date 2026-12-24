require "test_helper"

class SourceOverviewTest < ActiveSupport::TestCase
  test "daily_sent counts sends per day for each source, oldest first, with quiet days as zero" do
    betalist, wip = sources(:betalist), sources(:wip)

    series = Source.daily_sent([ betalist, wip ])

    assert_equal [ betalist.id, wip.id ], series.keys
    assert_equal 31, series[betalist.id].size # 30 days ago through today
    assert_equal [ 1, 1 ], series[betalist.id].last(2) # digest yesterday, welcome today
    assert_equal 2, series[betalist.id].sum # the delivery is not a send
    assert_equal 1, series[wip.id].sum # the 60 day old send is outside the window
    assert_equal 1, series[wip.id][-6]
  end

  test "daily_sent and overview_stats cover the same window" do
    source = sources(:betalist)
    message = messages(:welcome)
    message.events.create!(source: source, ses_message_id: message.ses_message_id, event_type: "Send",
      event_at: 30.days.ago.beginning_of_day + 1.minute, recipient_email: "edge@example.com")
    message.events.create!(source: source, ses_message_id: message.ses_message_id, event_type: "Send",
      event_at: 31.days.ago.end_of_day - 1.minute, recipient_email: "outside@example.com")

    assert_equal Source.overview_stats([ source ])[source.id][:sent_30d], Source.daily_sent([ source ])[source.id].sum
    assert_equal 1, Source.daily_sent([ source ])[source.id].first
  end
end
