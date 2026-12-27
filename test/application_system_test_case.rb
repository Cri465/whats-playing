require "test_helper"
require_relative "support/chrome_reset"
require_relative "support/film_wall_steps"
require_relative "support/replies"

# Tests in a real browser. Each is signed in as Sam, who follows ODEON Hull, at
# noon on 1 June 2027.
class ApplicationSystemTestCase < ActionDispatch::SystemTestCase
  include Devise::Test::IntegrationHelpers

  driven_by :selenium, using: :headless_chrome, screen_size: [ 1280, 900 ] do |options|
    # Chrome finds only the test server, so nothing comes from the internet.
    options.add_argument("--host-resolver-rules=MAP * ~NOTFOUND , EXCLUDE 127.0.0.1")
  end

  Capybara.app = Replies.new(Capybara.app)
  # Each held request keeps a thread, so more than the usual four.
  Capybara.server = :puma, { Silent: true, Threads: "0:16" }
  # For a slow machine. Less than the 10 seconds Replies holds a request.
  Capybara.default_max_wait_time = 5

  setup do
    travel_to Time.zone.local(2027, 6, 1, 12)
    # The fixture showing's time depends on when the fixtures were loaded.
    Showing.delete_all
    sign_in users(:sam)
  end

  # Super takes a failed test's screenshot, which needs the phone's size still set. Then
  # held replies are let go, and the page left until they have all gone: Capybara clears
  # the cookies next, and a reply after that would sign the next test in. A teardown
  # block would run too late.
  def before_teardown
    super
  ensure
    Replies.reset
    clear_phone_screen if @phone_screen
    leave_page if Capybara::Session.instance_created?
  end

  # The page may have asked for more before it was left.
  def after_teardown
    super
  ensure
    Replies.reset
  end

  def leave_page
    page.driver.browser.navigate.to("about:blank")
    page.server.wait_for_pending_requests
  end

  # A headless window can't be made this narrow.
  def use_phone_screen
    @phone_screen = true
    page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: 390, height: 844, deviceScaleFactor: 1, mobile: false)
  end

  def clear_phone_screen
    page.driver.browser.execute_cdp("Emulation.clearDeviceMetricsOverride")
  end

  # A held reply shows nothing new, so this looks for the request at the server.
  def wait_until_asked_for(path)
    page.document.synchronize do
      raise Capybara::ExpectationNotMet, "#{path} wasn't asked for" if Replies.requests.exclude?(path)
    end
  end

  # Nothing on a film's own page shows when its JavaScript has started, and until then
  # Turbo handles a click by itself.
  def wait_for_days_controller
    page.document.synchronize do
      started = evaluate_script(<<~JS)
        !!window.Stimulus?.getControllerForElementAndIdentifier(document.querySelector("[data-controller=film-days]"), "film-days")
      JS
      raise Capybara::ExpectationNotMet, "The film's days haven't started" unless started
    end
  end

  # Rails has a show of its own, which prints where a failed test's screenshot is.
  def show(film, month = nil, day = nil, hour = 19, **attrs)
    return super(film) if film.is_a?(String)
    raise ArgumentError, "Give the showing's month and day" unless month && day

    release = film.releases.first || film.releases.create!(kind: "wide", starts_on: Date.new(2027, 6, 1))
    Showing.create!(release: release, cinema: cinemas(:odeon_hull), starts_at: Time.zone.local(2027, month, day, hour), **attrs)
  end
end
