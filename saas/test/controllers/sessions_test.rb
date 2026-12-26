require "test_helper"

class Sessy::Saas::SessionsTest < ActionDispatch::IntegrationTest
  test "a blocked email domain gets no user and no code" do
    assert_no_difference [ -> { User.count }, -> { MagicLink.count } ] do
      assert_no_enqueued_emails do
        post session_path, params: { email_address: "probe@euploading.com" }
      end
    end
    assert_redirected_to new_session_path
  end

  test "a malformed email address gets no user and no code" do
    [ "a@example.com\r\nbcc: b@example.com", "a@example.com, b@example.com", "a@example.com b@example.com" ].each do |address|
      assert_no_difference [ -> { User.count }, -> { MagicLink.count } ] do
        assert_no_enqueued_emails do
          post session_path, params: { email_address: address }
        end
      end
      assert_redirected_to new_session_path
    end
  end

  test "an overlong email address is turned away before the domain check" do
    address = "a@#{"b." * 500}com"
    blocked_email = Sessy::Saas::Signup.method(:blocked_email?)
    Sessy::Saas::Signup.define_singleton_method(:blocked_email?) { |_| raise "domain check ran" }

    assert_no_difference -> { User.count } do
      post session_path, params: { email_address: address }
    end
    assert_redirected_to new_session_path
  ensure
    Sessy::Saas::Signup.define_singleton_method(:blocked_email?, blocked_email)
  end

  test "full sign-in round trip for an existing member" do
    user = create_member

    post session_path, params: { email_address: user.email_address }
    code = MagicLink.last.code

    post session_code_path, params: { code: code }
    assert_redirected_to root_path
    follow_redirect!
    assert_response :success
  end

  test "code from a different browser is rejected" do
    create_member
    post session_path, params: { email_address: "member@example.com" }
    code = MagicLink.last.code

    # New session (no pending-authentication cookie) simulates another browser.
    reset!
    post session_code_path, params: { code: code }
    assert_redirected_to new_session_path
  end

  test "a wrong-browser submission does not burn the real user's code" do
    create_member
    post session_path, params: { email_address: "member@example.com" }
    code = MagicLink.last.code

    # Attacker's browser (own pending cookie for a different email) submits the code.
    reset!
    post session_path, params: { email_address: "attacker@example.com" }
    post session_code_path, params: { code: code }
    assert_redirected_to session_code_path

    # The member's code is still valid — it wasn't consumed by the failed attempt.
    assert MagicLink.exists?(code: code)
  end

  test "an idle-expired session is rejected and requires re-auth" do
    user = create_member
    post session_path, params: { email_address: user.email_address }
    post session_code_path, params: { code: MagicLink.last.code }
    get root_path
    assert_response :success

    Session.last.update_column(:updated_at, 31.days.ago)

    assert_difference -> { Session.count }, -1 do
      get root_path
    end
    assert_redirected_to new_session_path
  end

  test "guesses for one address are limited across IP addresses" do
    user = create_member
    with_counting_rate_limits do
      post session_path, params: { email_address: user.email_address }
      code = MagicLink.last.code

      50.times { |i| post session_code_path, params: { code: "wrong" }, env: { "REMOTE_ADDR" => "10.0.0.#{i}" } }

      assert_no_difference -> { Session.count } do
        post session_code_path, params: { code: code }, env: { "REMOTE_ADDR" => "10.0.1.1" }
      end
      assert_equal "Too many attempts. Try again in 15 minutes.", flash[:alert]
    end
  end

  test "a code cannot be reused" do
    user = create_member
    post session_path, params: { email_address: user.email_address }
    code = MagicLink.last.code

    post session_code_path, params: { code: code }
    assert_no_difference -> { Session.count } do
      post session_code_path, params: { code: code }
    end
    assert_not MagicLink.exists?(code: code)
  end

  test "unknown and known emails produce identical responses" do
    create_member

    post session_path, params: { email_address: "member@example.com" }
    known_status, known_location = response.status, response.headers["Location"]
    reset!
    post session_path, params: { email_address: "stranger@example.com" }

    assert_equal known_status, response.status
    assert_equal known_location, response.headers["Location"]
  end

  test "unknown email creates a user and mints a sign_up code" do
    assert_difference -> { User.count }, 1 do
      post session_path, params: { email_address: "new@example.com" }
    end
    assert MagicLink.last.for_sign_up?
  end

  test "hosted mode does not accept the old shared Basic credential" do
    with_env("HTTP_AUTH_USERNAME" => "admin", "HTTP_AUTH_PASSWORD" => "secret") do
      get root_path, headers: { "Authorization" => ActionController::HttpAuthentication::Basic.encode_credentials("admin", "secret") }
      assert_redirected_to new_session_path
    end
  end

  test "sign out destroys the session" do
    user = create_member
    post session_path, params: { email_address: user.email_address }
    post session_code_path, params: { code: MagicLink.last.code }

    assert_difference -> { Session.count }, -1 do
      delete session_path
    end
    assert_redirected_to new_session_path
  end

  test "sign out destroys the session of a pending account" do
    user = User.create!(email_address: "pending@example.com")
    Account.create!(name: "Pending").memberships.create!(user: user)

    assert_sign_out_destroys_session_of user
  end

  test "sign out destroys the session of a user who has not completed signup" do
    assert_sign_out_destroys_session_of User.create!(email_address: "incomplete@example.com")
  end

  private

  def assert_sign_out_destroys_session_of(user)
    post session_path, params: { email_address: user.email_address }
    post session_code_path, params: { code: MagicLink.last.code }

    assert_difference -> { user.sessions.count }, -1 do
      delete session_path
    end
    assert_redirected_to new_session_path
  end

  # The test environment's null store never counts, so rate limits never trip.
  def with_counting_rate_limits
    store = Sessy::Saas::Sessions::CodesController.cache_store
    counter = ActiveSupport::Cache::MemoryStore.new
    store.define_singleton_method(:increment) { |*args, **options| counter.increment(*args, **options) }
    yield
  ensure
    store.singleton_class.remove_method(:increment)
  end

  def create_member(email: "member@example.com")
    user = User.create!(email_address: email)
    accounts(:instance).memberships.create!(user: user)
    user
  end

  def with_env(vars)
    originals = vars.transform_values { |_| :missing }
    vars.each { |k, v| originals[k] = ENV[k]; ENV[k] = v }
    yield
  ensure
    originals.each { |k, v| v == :missing ? ENV.delete(k) : ENV[k] = v }
  end
end
