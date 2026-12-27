require "application_system_test_case"

# Following from the results on a phone, where they are a long way down the page.
class FollowInPlaceTest < ApplicationSystemTestCase
  setup { use_phone_screen }

  def visit_results(browser_holds_place: false)
    hull = places(:hull)
    visit cinemas_path(lat: hull.latitude, lng: hull.longitude, place: "Hull", radius: 10)
    assert_selector ".leaflet-container"
    # Chrome holds the place by itself in some cases. Not every phone's browser does.
    execute_script("document.documentElement.style.overflowAnchor = 'none'") unless browser_holds_place
  end

  def result(name) = find("[data-cinema]", text: name)

  # How far a cinema in the results is from the top of the screen.
  def top_of(name) = evaluate_script("arguments[0].getBoundingClientRect().top", result(name))

  # Presses a cinema's button, and checks it's then the other one, in the same place.
  def assert_stays_put(name, press:, becomes:)
    execute_script("arguments[0].scrollIntoView({ block: 'center' })", result(name))
    before = top_of(name)
    within(result(name)) { click_button press }
    within("[data-cinema]", text: name) { assert_button becomes, exact: true }
    assert_operator evaluate_script("scrollY"), :>, 0
    assert_in_delta before, top_of(name), 2
  end

  test "following and unfollowing leave the cinema where it was on the screen" do
    visit_results
    assert_stays_put "Vue Hull", press: "Follow", becomes: "Unfollow"
    assert_selector "[data-followed]", text: "Vue Hull"
    assert_stays_put "Vue Hull", press: "Unfollow", becomes: "Follow"
    assert_no_selector "[data-followed]", text: "Vue Hull"
  end

  test "so does a first follow, which adds the list of your cinemas above" do
    sign_out :user
    visit_results
    assert_stays_put "ODEON Hull", press: "Follow", becomes: "Unfollow"
    assert_stays_put "Vue Hull", press: "Follow", becomes: "Unfollow"
    assert_selector "[data-followed]", count: 2
  end

  test "nor does it move twice in a browser that holds the place by itself" do
    visit_results(browser_holds_place: true)
    assert_stays_put "Vue Hull", press: "Follow", becomes: "Unfollow"
    assert_stays_put "Vue Hull", press: "Unfollow", becomes: "Follow"
  end

  test "the map is left as it was" do
    visit_results
    execute_script("document.querySelector('.leaflet-container').seen = true")
    assert_stays_put "Vue Hull", press: "Follow", becomes: "Unfollow"
    assert evaluate_script("document.querySelector('.leaflet-container')?.seen")
    assert_selector ".leaflet-container .leaflet-control-zoom"
  end

  test "being refused a follow goes to the top, where it says why" do
    sign_out :user
    visit_results
    stub_const(User, :GUEST_LIMIT, 1) do
      assert_stays_put "ODEON Hull", press: "Follow", becomes: "Unfollow"
      within(result("Vue Hull")) { click_button "Follow" }
      assert_selector "[data-flash=alert]", text: "Sign up to follow more."
    end
    assert_equal 0, evaluate_script("scrollY")
  end
end
