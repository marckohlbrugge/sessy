# Orchestrates signup completion: a signed-in, membership-less user names
# themselves and gets an approved account with an owner membership and a
# first source to set up. Plain ActiveModel object, not a table.
class Sessy::Saas::Signup
  include ActiveModel::Model

  attr_accessor :user, :name
  attr_reader :source

  validates :name, presence: true
  validates :user, presence: true

  # Hosted accounts default to 30-day retention (U6 owns resolution/enforcement).
  HOSTED_RETENTION_DAYS = 30

  # Every account starts with one source so the signup redirect can land on a
  # Setup page straight away instead of on an empty sources index.
  FIRST_SOURCE_NAME = "Production"

  # Email domains that may not sign in or sign up, on top of the vendored
  # disposable-domain list (refresh it with `rake saas:disposable_email:download`).
  BLOCKED_EMAIL_DOMAINS = %w[ euploading.com ].freeze
  DISPOSABLE_DOMAINS_PATH = Sessy::Saas::Engine.root.join("data/disposable_email_domains.txt")

  # While true, new accounts start unapproved: the owner sees the pending page
  # and the operator approves from the admin signup email, which sends the
  # welcome email. Temporary since SES-29; set to false to auto-approve again.
  class_attribute :approval_required, default: true

  # Matches the domain and every parent domain, so mx.example.com is blocked
  # when example.com is.
  def self.blocked_email?(email_address)
    labels = email_address.to_s.split("@").last.to_s.downcase.split(".")
    (0...labels.size - 1).any? { |i| blocked_domains.include?(labels[i..].join(".")) }
  end

  def self.blocked_domains
    @blocked_domains ||= Set.new(File.readlines(DISPOSABLE_DOMAINS_PATH, chomp: true)).merge(BLOCKED_EMAIL_DOMAINS).freeze
  end

  def complete
    return false unless valid?

    created = false
    account = ActiveRecord::Base.transaction do
      # Serialize completions per user: a double-submitted form (or two tabs)
      # otherwise passes the controller's membership check twice and creates
      # two accounts. The second caller waits on the row lock, then finds the
      # account the first one made.
      user.lock!
      user.accounts.order(:id).first || begin
        created = true
        create_account
      end
    end
    @source = account.sources.order(:id).first

    if created
      # After the transaction, so the jobs can't race an uncommitted account.
      # Not Account#approve!: that would enqueue the welcome email mid-transaction.
      Sessy::Saas::AdminMailer.new_signup(account).deliver_later
      Sessy::Saas::ApprovalMailer.welcome(account).deliver_later if account.approved?
    end
    account
  end

  private

  # Approved on the spot unless approval_required: approved_at doubles as the
  # suspension switch (the operator nulls it by hand to stop an abusive account).
  def create_account
    Account.create!(name: account_name, retention_days: HOSTED_RETENTION_DAYS, approved_at: (Time.current unless approval_required)).tap do |account|
      account.memberships.create!(user: user, role: "owner")
      # The first colour in the palette is what next_available_color picks
      # for an account with no sources yet; skip the query.
      account.sources.create!(name: FIRST_SOURCE_NAME, color: Source::Colors::ALL.first)
    end
  end

  def account_name
    "#{name}'s Sessy"
  end
end
