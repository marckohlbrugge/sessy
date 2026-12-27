class Source < ApplicationRecord
  include Colors
  include RetentionPolicy
  include SetupStatus
  include LaunchStack

  belongs_to :account, default: -> { Account.instance }
  has_many :messages, dependent: :destroy
  has_many :events

  validates :name, presence: true
  validates :token, uniqueness: true

  before_validation :generate_token, on: :create

  # Declared after has_many :messages, so this source's own messages and their
  # events are already gone.
  before_destroy :hand_over_remaining_events

  scope :alphabetically, -> { order(name: :asc) }

  # Health stats for a set of sources, shared by the sources index and the MCP
  # list_sources tool.
  def self.overview_stats(sources)
    source_ids = sources.map(&:id)
    last_30_days = 30.days.ago.beginning_of_day..Time.current.end_of_day

    counts = Event.where(source_id: source_ids, event_at: last_30_days, event_type: %i[send bounce complaint])
      .group(:source_id, :event_type)
      .count

    # One MAX per source rather than a grouped MAX: Postgres answers the former
    # from an index but the latter with a full table scan.
    last_event_at = sources.to_h { |source| [ source.id, source.events.maximum(:event_at) ] }

    source_ids.index_with do |id|
      sent = counts[[ id, "send" ]] || 0
      bounced = counts[[ id, "bounce" ]] || 0
      complained = counts[[ id, "complaint" ]] || 0
      {
        sent_30d: sent,
        bounce_rate: sent.positive? ? (bounced.to_f / sent * 100) : nil,
        complaint_rate: sent.positive? ? (complained.to_f / sent * 100) : nil,
        last_event_at: last_event_at[id]
      }
    end
  end

  # Suggested AWS resource names for the setup guide, derived from the source
  # name so they read naturally in the SES console. Names that parameterize
  # to nothing (non-Latin scripts) fall back to the source id, and the slug is
  # capped so the longest derived name fits SES's 64-character limit.
  RESOURCE_SLUG_MAX_LENGTH = 64 - "-ses-events".length

  # How long SNS keeps retrying a webhook that is unreachable: 3 retries 20
  # seconds apart, then 26 retries 2 minutes apart, about 53 minutes in all.
  # SNS caps the total at one hour. config/cloudformation/sessy-ses.yml sets
  # the same policy; a test keeps the two in step.
  SNS_RETRY_POLICY = {
    "minDelayTarget" => 20,
    "maxDelayTarget" => 120,
    "numRetries" => 29,
    "numNoDelayRetries" => 0,
    "numMinDelayRetries" => 3,
    "numMaxDelayRetries" => 26,
    "backoffFunction" => "linear"
  }.freeze

  def config_set_name
    "#{resource_slug}-ses"
  end

  # The retry policy the CloudFormation template sets on the subscription, as
  # the --attributes value for `aws sns subscribe`.
  def sns_subscription_attributes
    { "DeliveryPolicy" => { "healthyRetryPolicy" => SNS_RETRY_POLICY }.to_json }.to_json
  end

  def sns_topic_name
    "#{resource_slug}-ses-events"
  end

  private

  def resource_slug
    slug = name.parameterize[0, RESOURCE_SLUG_MAX_LENGTH].sub(/-+\z/, "")
    slug.presence || "source-#{id}"
  end

  # Sources in one account can record events on each other's messages. Those
  # go to the message's source, which keeps its full history.
  def hand_over_remaining_events
    events.update_all("source_id = (SELECT messages.source_id FROM messages WHERE messages.id = events.message_id)")
  end

  def generate_token
    self.token ||= SecureRandom.uuid
  end
end
