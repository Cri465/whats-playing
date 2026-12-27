require "test_helper"
require_relative "support/chrome_reset"

# Tests in a real browser. Each is signed in as Sam, who follows ODEON Hull, at
# noon on 1 June 2027.
class ApplicationSystemTestCase < ActionDispatch::SystemTestCase
  include Devise::Test::IntegrationHelpers

  driven_by :selenium, using: :headless_chrome, screen_size: [ 1280, 900 ] do |options|
    # Chrome finds only the test server, so nothing comes from the internet.
    options.add_argument("--host-resolver-rules=MAP * ~NOTFOUND , EXCLUDE 127.0.0.1")
  end

  Capybara.server = :puma, { Silent: true }

  setup do
    travel_to Time.zone.local(2027, 6, 1, 12)
    # The fixture showing's time depends on when the fixtures were loaded.
    Showing.delete_all
    sign_in users(:sam)
  end

  # Rails has a show of its own, which prints where a failed test's screenshot is.
  def show(film, month = nil, day = nil, hour = 19, **attrs)
    return super(film) if film.is_a?(String)

    release = film.releases.first || film.releases.create!(kind: "wide", starts_on: Date.new(2027, 6, 1))
    Showing.create!(release: release, cinema: cinemas(:odeon_hull), starts_at: Time.zone.local(2027, month, day, hour), **attrs)
  end
end
