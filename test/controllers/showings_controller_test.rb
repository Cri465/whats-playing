require "test_helper"

class ShowingsControllerTest < ActionDispatch::IntegrationTest
  RITZY = [ 51.4613, -0.1156 ].freeze
  CURZON_SOHO = [ 51.5129, -0.1316 ].freeze

  setup do
    @user = create_user(home_latitude: RITZY[0], home_longitude: RITZY[1],
                        home_postcode: "SW2 1JG", search_radius_miles: 10)
    @cinema = create_cinema(name: "Curzon Soho", site_slug: "soho",
                            latitude: CURZON_SOHO[0], longitude: CURZON_SOHO[1])
  end

  def create_listing(kind: "wide", title: "Anora", days_from_now: 1, hour: 19)
    film = create_film(title: title, year: 2026)
    release = create_release(film: film, kind: kind,
                             starts_on: Date.current, ends_on: Date.current + 14)
    create_showing(release: release, cinema: @cinema,
                   starts_at: Time.zone.now.change(hour: hour) + days_from_now.days)
  end

  test "requires authentication" do
    get showings_path

    assert_redirected_to new_user_session_path
  end

  test "lists showings near the signed-in user" do
    create_listing(title: "Anora")
    sign_in @user

    get showings_path

    assert_response :success
    assert_select "body", text: /Anora/
    assert_select "body", text: /Curzon Soho/
  end

  test "groups showings by day" do
    create_listing(title: "Anora", days_from_now: 1)
    create_listing(title: "Heat", days_from_now: 3)
    sign_in @user

    get showings_path

    assert_select "[data-day]", count: 2
  end

  test "flags a re-release" do
    create_listing(kind: "re_release", title: "Vertigo")
    sign_in @user

    get showings_path

    assert_select "body", text: /Re-release/
  end

  test "never describes an engagement as ending" do
    create_listing
    sign_in @user

    get showings_path

    assert_no_match(/\bends\b/i, response.body)
  end

  test "prompts for a location when the user has none" do
    # Review Focus 3: every account is in this state right after signup,
    # because phase 1 has no geocoding.
    unlocated = create_user(home_latitude: nil, home_longitude: nil)
    sign_in unlocated

    get showings_path

    assert_response :success
    assert_select "body", text: /location/i
  end

  test "honours an explicit radius" do
    create_listing
    sign_in @user

    get showings_path(radius: 1)

    assert_response :success
    assert_select "body", text: /no showings/i
  end

  test "honours an explicit day count" do
    create_listing(days_from_now: 20)
    sign_in @user

    get showings_path(days: 7)
    assert_select "body", text: /no showings/i

    get showings_path(days: 30)
    assert_select "body", text: /Anora/
  end

  test "filters by kind" do
    create_listing(kind: "wide", title: "Anora")
    create_listing(kind: "re_release", title: "Vertigo", hour: 20)
    sign_in @user

    get showings_path(kind: "re_release")

    assert_select "body", text: /Vertigo/
    assert_no_match(/Anora/, response.body)
  end

  test "survives nonsense radius and day parameters" do
    # Review Focus 4: these arrive from shared links and crawlers.
    create_listing
    sign_in @user

    [ { radius: "abc" }, { days: "abc" }, { radius: -4 }, { days: 0 },
      { radius: 99_999 }, { days: 99_999 }, { kind: "sing_along" } ].each do |params|
      get showings_path(**params)

      assert_response :success, "failed for #{params.inspect}"
    end
  end

  test "root path serves the listings" do
    create_listing(title: "Anora")
    sign_in @user

    get root_path

    assert_response :success
    assert_select "body", text: /Anora/
    assert_select "body", text: /Curzon Soho/
  end

  test "renders a showing with no screen name without a dangling separator" do
    # Most scraped listings carry no screen, so this is the common case, not
    # an edge one. An empty screen_name must not leave "()" on the page.
    listing = create_listing(title: "Anora")
    listing.update!(screen_name: "")
    sign_in @user

    get showings_path

    assert_response :success
    assert_select "body", text: /Anora/
    assert_no_match(/\(\s*\)/, response.body, "empty screen_name left a bare () on the page")
  end

  test "shows the unmatched title backlog as a count" do
    chain = create_chain(slug: "other")
    FilmAlias.create!(raw_title: "Something Unplaceable", source_chain: chain)
    sign_in @user

    get showings_path

    assert_select "[data-unmatched-count]", text: "1"
  end

  test "hides the backlog when there is nothing unmatched" do
    sign_in @user

    get showings_path

    assert_select "[data-unmatched-count]", count: 0
  end
end
