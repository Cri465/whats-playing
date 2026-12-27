require "application_system_test_case"

# The whole way for someone new: find a cinema, follow it, see what's on, and sign up.
class GuestJourneyTest < ApplicationSystemTestCase
  setup { sign_out :user }

  def assert_vertigo_on_home_page
    assert_selector "h1", text: "What's on"
    assert_selector "[aria-label='Your cinemas']", text: "ODEON Hull"
    assert_selector "a[aria-expanded]", text: "Vertigo"
  end

  test "a cinema followed without an account is still followed after signing up" do
    show films(:vertigo), 6, 1
    visit root_path
    fill_in "Search for location", with: "hul"
    find("[role=option]", text: "Kingston upon Hull, England").click
    within("[data-cinema]", text: "ODEON Hull") { click_button "Follow" }
    assert_selector "h2", text: "Your cinemas"
    assert_text "Saved in this browser only."
    click_link "Films"
    assert_vertigo_on_home_page

    click_link "Sign up"
    fill_in "Email", with: "new@example.com"
    fill_in "Password", with: "password123"
    fill_in "Password confirmation", with: "password123"
    click_button "Sign up"
    assert_button "Sign out"
    assert_vertigo_on_home_page

    click_link "Find cinemas"
    assert_selector "h2", text: "Your cinemas"
    assert_selector "[data-followed]", text: "ODEON Hull"
    assert_no_text "Saved in this browser only."
  end
end
