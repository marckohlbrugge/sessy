require "test_helper"

# Chrome 158 rejects the Storage.clearDataForOrigin(origin: "*") call Capybara
# 3.40 makes on every reset; clear cookies instead until Capybara catches up.
module ChromeWildcardStorageReset
  private

  def execute_cdp(cmd, params = {})
    super
  rescue Selenium::WebDriver::Error::InvalidArgumentError
    raise unless cmd == "Storage.clearDataForOrigin"
    super("Network.clearBrowserCookies")
  end
end
require "capybara/selenium/driver_specializations/chrome_driver"
Capybara::Selenium::Driver::ChromeDriver.prepend(ChromeWildcardStorageReset)

class ApplicationSystemTestCase < ActionDispatch::SystemTestCase
  driven_by :selenium, using: :headless_chrome, screen_size: [ 1400, 1400 ]

  # These assert OSS UI behavior and run green in both adapter legs. In hosted
  # mode the whole app is behind session auth; the auth and tenant flows are
  # covered by saas/test integration tests, so skip the OSS system suite here
  # rather than plumb a cross-thread session into every case.
  setup do
    skip "OSS system tests run in OSS mode; hosted flows are covered by saas/test" if Sessy.saas?
  end
end
