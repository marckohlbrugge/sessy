class Sessy::Saas::SessionsController < ApplicationController
  allow_unauthenticated_access only: [ :new, :create ]
  # Signing out has to work while the account is pending, paused or incomplete.
  allow_pending_access only: :destroy
  allow_incomplete_signup only: :destroy

  # Per-IP throttle, plus a per-target-email throttle so the endpoint can't be
  # used to spam one victim's inbox (or burn SES reputation) from rotating IPs.
  rate_limit to: 10, within: 3.minutes, only: :create, with: :rate_limit_exceeded
  rate_limit to: 5, within: 3.minutes, only: :create, by: -> { params[:email_address].to_s.strip.downcase }, with: :rate_limit_exceeded

  layout "sessy/saas/public"

  def new
  end

  def create
    # Ahead of the domain check, whose cost grows with the address.
    if email_address.length > User::EMAIL_ADDRESS_MAX_LENGTH
      return redirect_to new_session_path, alert: "Enter a valid email address."
    end

    if Sessy::Saas::Signup.blocked_email?(email_address)
      return redirect_to new_session_path, alert: "Sign-ups from this email domain aren't accepted."
    end

    user = User.find_or_create_by(email_address: email_address)
    return redirect_to new_session_path, alert: "Enter a valid email address." unless user.persisted?

    purpose = user.memberships.none? ? :sign_up : :sign_in
    magic_link = user.mint_magic_link(purpose: purpose)

    Sessy::Saas::CodeMailer.sign_in_code(magic_link).deliver_later
    set_pending_authentication_token(magic_link)
    serve_development_code(magic_link)

    redirect_to session_code_path
  end

  def destroy
    terminate_session
    redirect_to new_session_path
  end

  private

  def email_address
    params.expect(:email_address).to_s.strip.downcase
  end

  def rate_limit_exceeded
    redirect_to new_session_path, alert: "Too many attempts. Try again later."
  end
end
