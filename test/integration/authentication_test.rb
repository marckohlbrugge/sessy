require "test_helper"

class AuthenticationTest < ActionDispatch::IntegrationTest
  VARIABLES = %w[ HTTP_AUTH_USERNAME HTTP_AUTH_PASSWORD DISABLE_AUTH_WARNING ]

  setup { skip "the hosted edition has its own sign-in" if Sessy.saas? }

  test "production without credentials serves the dashboard with a warning" do
    in_production do
      get sources_path

      assert_response :success
      assert_select "strong", "No auth configured."
    end
  end

  test "production with only one of the credentials serves the dashboard with a warning" do
    in_production("HTTP_AUTH_PASSWORD" => "secret") do
      get sources_path

      assert_response :success
      assert_select "strong", "No auth configured."
    end
  end

  test "the warning can be turned off" do
    in_production("DISABLE_AUTH_WARNING" => "true") do
      get sources_path

      assert_response :success
      assert_select "strong", text: "No auth configured.", count: 0
    end
  end

  test "production with credentials asks for them" do
    in_production("HTTP_AUTH_USERNAME" => "admin", "HTTP_AUTH_PASSWORD" => "secret") do
      get sources_path
      assert_response :unauthorized

      get sources_path, headers: { "Authorization" => ActionController::HttpAuthentication::Basic.encode_credentials("admin", "secret") }
      assert_response :success
      assert_select "strong", text: "No auth configured.", count: 0
    end
  end

  private

  def in_production(values = {})
    original_rails_env = Rails.env
    original_env = ENV.to_h.slice(*VARIABLES)
    Rails.env = "production"
    VARIABLES.each { |name| ENV[name] = values[name] }
    yield
  ensure
    Rails.env = original_rails_env
    VARIABLES.each { |name| ENV[name] = original_env[name] }
  end
end
