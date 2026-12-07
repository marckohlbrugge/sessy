require "test_helper"

class Sessy::Saas::SignupTest < ActiveSupport::TestCase
  include ActionMailer::TestHelper

  setup do
    @user = User.create!(email_address: "casey@example.com")
    Sessy::Saas::Signup.approval_required = false
  end

  teardown do
    Sessy::Saas::Signup.approval_required = true
  end

  test "complete creates an approved account with one Production source and emails both sides" do
    signup = Sessy::Saas::Signup.new(user: @user, name: "Casey")

    account = nil
    assert_enqueued_emails 2 do
      account = signup.complete
    end

    assert account.approved?
    assert_equal "Casey's Sessy", account.name
    assert_equal Sessy::Saas::Signup::HOSTED_RETENTION_DAYS, account.retention_days
    assert_equal "owner", account.memberships.find_by(user: @user).role

    assert_equal [ "Production" ], account.sources.pluck(:name)
    assert_includes Source::Colors::ALL, account.sources.first.color

    assert_enqueued_email_with Sessy::Saas::AdminMailer, :new_signup, args: [ account ]
    assert_enqueued_email_with Sessy::Saas::ApprovalMailer, :welcome, args: [ account ]
  end

  test "complete for a user who already has an account returns it without creating or emailing again" do
    first = Sessy::Saas::Signup.new(user: @user, name: "Casey").complete
    repeat = Sessy::Saas::Signup.new(user: @user, name: "Casey again")

    assert_no_difference [ -> { Account.count }, -> { Membership.count }, -> { Source.count } ] do
      assert_no_enqueued_emails do
        assert_equal first, repeat.complete
      end
    end

    assert_equal first.sources.sole, repeat.source
  end

  test "complete with an invalid name creates nothing and enqueues nothing" do
    signup = Sessy::Saas::Signup.new(user: @user, name: "")

    assert_no_difference [ -> { Account.count }, -> { Membership.count }, -> { Source.count } ] do
      assert_no_enqueued_emails do
        assert_not signup.complete
      end
    end
  end

  test "with approval required, complete creates a pending account and emails only the operator" do
    Sessy::Saas::Signup.approval_required = true

    account = nil
    assert_enqueued_emails 1 do
      account = Sessy::Saas::Signup.new(user: @user, name: "Casey").complete
    end

    assert_not account.approved?
    assert_enqueued_email_with Sessy::Saas::AdminMailer, :new_signup, args: [ account ]
  end

  test "blocked_email? matches blocked domains and their subdomains only" do
    assert Sessy::Saas::Signup.blocked_email?("someone@euploading.com")
    assert Sessy::Saas::Signup.blocked_email?("someone@EUploading.com")
    assert Sessy::Saas::Signup.blocked_email?("someone@mx.euploading.com")
    assert_not Sessy::Saas::Signup.blocked_email?("someone@noteuploading.com")
    assert_not Sessy::Saas::Signup.blocked_email?("someone@example.com")
  end

  test "blocked_email? blocks domains on the disposable list" do
    %w[ yopmail.com merepost.com fextemp.com moblha.com ].each do |domain|
      assert Sessy::Saas::Signup.blocked_email?("someone@#{domain}"), domain
    end
    assert_not Sessy::Saas::Signup.blocked_email?("someone@gmail.com")
    assert_not Sessy::Saas::Signup.blocked_email?("someone@com")
  end
end
