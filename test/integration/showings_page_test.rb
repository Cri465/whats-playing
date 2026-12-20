require "test_helper"

class ShowingsPageTest < ActionDispatch::IntegrationTest
  setup do
    @user = create_user(home_latitude: 51.5, home_longitude: -0.1, search_radius_miles: 5)
    @cinema = create_cinema(name: "The Ritzy", latitude: 51.5, longitude: -0.1)
    @start = 2.days.from_now.in_time_zone.change(hour: 19, min: 30)
  end

  def create_listing(title: "Vertigo", screen_name: "Screen 1", cinema: @cinema, starts_at: @start, release: {}, **attrs)
    film = create_film(title: title)
    create_showing(cinema: cinema, starts_at: starts_at, screen_name: screen_name,
                   release: create_release(film: film, **release), **attrs)
  end

  test "signed-out visitors are sent to sign in" do
    get "/showings"
    assert_redirected_to new_user_session_path
    get "/"
    assert_redirected_to new_user_session_path
  end

  test "showings are listed under their day with film, time, cinema, screen and distance" do
    create_listing
    sign_in @user
    get "/showings"
    assert_response :success
    assert_select "section[data-day='#{@start.to_date}']" do
      assert_select "li", text: /Vertigo/
      assert_select "li", text: /19:30/
      assert_select "li", text: /The Ritzy \(Screen 1\)/
      assert_select "li", text: /0\.0 mi/
    end
  end

  test "no brackets without a screen name" do
    create_listing(screen_name: "")
    sign_in @user
    get "/showings"
    assert_select "li", text: /The Ritzy/
    assert_select "li", text: /\(\)/, count: 0
  end

  test "the root shows the same page" do
    create_listing
    sign_in @user
    get "/"
    assert_response :success
    assert_select "section[data-day] li", text: /Vertigo/
  end

  test "the user's own radius is the default" do
    far = create_cinema(name: "Faraway", latitude: 51.6, longitude: -0.1)
    create_listing(title: "Far Film", cinema: far)
    sign_in @user
    get "/showings"
    assert_select "li", text: /Far Film/, count: 0
    @user.update!(search_radius_miles: 20)
    get "/showings"
    assert_select "li", text: /Far Film/
  end

  test "a user with no location is told so and sees no list" do
    create_listing
    sign_in create_user
    get "/showings"
    assert_response :success
    assert_select "p", text: /no location/i
    assert_select "section[data-day]", count: 0
  end

  test "no results says so" do
    sign_in @user
    get "/showings"
    assert_select "p", text: /Nothing is showing/
  end

  test "each showing has a badge for its kind and one per format" do
    create_listing(release: { kind: "re_release" }, formats: [ "4K restoration", "35mm" ])
    sign_in @user
    get "/showings"
    assert_select "li [data-badge]", count: 3
    assert_select "li [data-badge]:nth-of-type(1)", text: "Re-release"
    assert_select "li [data-badge]:nth-of-type(2)", text: "4K restoration"
    assert_select "li [data-badge]:nth-of-type(3)", text: "35mm"
  end

  test "limited, preview and special kinds are badged and wide is not" do
    { "limited" => "Limited", "preview" => "Preview", "special" => "Special" }.each do |kind, label|
      create_listing(title: label, release: { kind: kind })
    end
    create_listing(title: "Plain", release: { kind: "wide" })
    sign_in @user
    get "/showings"
    %w[Limited Preview Special].each do |label|
      assert_select "li", text: /#{label}/ do
        assert_select "[data-badge]", text: label
      end
    end
    assert_select "li", text: /Plain/ do
      assert_select "[data-badge]", count: 0
    end
  end

  test "a one day release reads Showing and the date" do
    create_listing(release: { starts_on: Date.new(2026, 12, 21), ends_on: Date.new(2026, 12, 21) })
    sign_in @user
    get "/showings"
    assert_select "li", text: /Showing 21 December(?! until)/
    assert_select "li", text: /until at least/, count: 0
  end

  test "a longer release reads until at least the last known date, and never ends" do
    create_listing(release: { starts_on: Date.new(2026, 12, 21), ends_on: Date.new(2026, 12, 23) })
    sign_in @user
    get "/showings"
    assert_select "li", text: /Showing 21 December until at least 23 December/
    assert_no_match(/ends/i, response.body)
  end
end
