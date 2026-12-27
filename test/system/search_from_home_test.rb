require "application_system_test_case"

# The search for cinemas on the films pages, for someone following nothing.
class SearchFromHomeTest < ApplicationSystemTestCase
  setup { sign_out :user }

  # Answers for the browser when a page asks where it is.
  def stand_at(place)
    browser = page.driver.browser
    browser.execute_cdp("Browser.grantPermissions", permissions: [ "geolocation" ])
    browser.execute_cdp("Emulation.setGeolocationOverride", latitude: place.latitude.to_f, longitude: place.longitude.to_f, accuracy: 10)
  end

  teardown { page.driver.browser.execute_cdp("Browser.resetPermissions") }

  def assert_cinemas_near(place)
    assert_selector "h1", text: "Find cinemas"
    assert_selector "h2", text: "Cinemas within 10 miles of #{place}"
    assert_selector "[data-cinema]", text: "ODEON Hull"
  end

  test "a place suggested on the home page leads to the cinemas near it" do
    visit root_path
    fill_in "Search for location", with: "hul"
    find("[role=option]", text: "Kingston upon Hull, England").click
    assert_cinemas_near "Kingston upon Hull, England"
  end

  # There's no map on the page.
  test "Use my location works on both films pages" do
    stand_at places(:hull)
    [ root_path, films_path ].each do |path|
      visit path
      click_button "Use my location"
      assert_cinemas_near "your location"
    end
  end
end
