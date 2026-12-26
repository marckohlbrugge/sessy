class User < ApplicationRecord
  # The longest address SMTP can carry (RFC 5321).
  EMAIL_ADDRESS_MAX_LENGTH = 254

  has_many :memberships, dependent: :destroy
  has_many :accounts, through: :memberships
  has_many :sessions, dependent: :destroy
  has_many :magic_links, dependent: :destroy

  normalizes :email_address, with: ->(e) { e.strip.downcase }

  validates :email_address, presence: true, uniqueness: true, length: { maximum: EMAIL_ADDRESS_MAX_LENGTH }, format: { with: URI::MailTo::EMAIL_REGEXP }

  # Core only mints the record; the hosted engine owns delivery (its controllers
  # send the code mailer). OSS never sends email.
  def mint_magic_link(purpose: :sign_in)
    magic_links.create!(purpose: purpose)
  end
end
