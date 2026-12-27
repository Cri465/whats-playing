require "test_helper"

# People using the site without an account, remembered by a cookie.
class GuestsTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  RESULTS = "http://www.example.com/cinemas?lat=53.8&lng=-1.55&place=Leeds&radius=10"

  def followed = css_select("[data-followed] [data-name]").map(&:text)

  def follow(cinema, headers = {}) = post(cinema_follow_path(cinema), headers:)

  # The guest cookie as the last reply set it, with its attributes.
  def guest_cookie_set = Array(response.headers["Set-Cookie"]).flat_map(&:lines).find { |line| line.start_with?("guest=") }

  # What the guest cookie would hold if the app had put this id in it.
  def signed(id)
    jar = ActionDispatch::Request.new(Rails.application.env_config.dup).cookie_jar
    jar.signed[:guest] = id
    jar[:guest]
  end

  test "looking for cinemas makes no guest, and sets no guest cookie" do
    assert_no_difference -> { User.count } do
      [ "/cinemas", "/cinemas?q=hull", "/cinemas?lat=53.74&lng=-0.34", "/places?q=hull" ].each do |path|
        get path
        assert_response :success, path
        assert_nil cookies[:guest], path
      end
    end
  end

  test "a guest is found by their cookie" do
    users(:kim).follow(cinemas(:odeon_hull))
    cookies[:guest] = signed(users(:kim).id)
    get "/cinemas"
    assert_equal [ "ODEON Hull" ], followed
  end

  test "an account's id in the guest cookie finds nobody" do
    assert_equal [ cinemas(:odeon_hull) ], users(:sam).followed_cinemas.to_a
    cookies[:guest] = signed(users(:sam).id)
    get "/cinemas"
    assert_response :success
    assert_empty followed
  end

  test "another account's id in the guest cookie takes nothing from it" do
    cookies[:guest] = signed(users(:sam).id)
    sign_in users(:jo)
    get "/cinemas"
    assert_empty followed
    assert_equal [ cinemas(:odeon_hull) ], users(:sam).followed_cinemas.to_a
  end

  test "an altered guest cookie finds nobody" do
    users(:kim).follow(cinemas(:odeon_hull))
    cookie = signed(users(:kim).id)
    [ users(:kim).id.to_s, cookie.chop, cookie.sub(/\A./) { |first| first == "A" ? "B" : "A" }, "" ].each do |altered|
      cookies[:guest] = altered
      get "/cinemas"
      assert_response :success, altered
      assert_empty followed, altered
    end
  end

  test "signed in, the account's cinemas are shown whatever the guest cookie says" do
    cookies[:guest] = signed(users(:kim).id)
    sign_in users(:sam)
    get "/cinemas"
    assert_equal [ "ODEON Hull" ], followed
  end

  test "the first follow makes a guest, who is remembered and goes back to the results" do
    get RESULTS
    assert_enqueued_with(job: Showings::RefreshCinemaJob, queue: "within_5_seconds") do
      assert_difference(-> { User.guests.count } => 1, -> { User.count } => 1) do
        follow cinemas(:vue_leeds), "Referer" => RESULTS
      end
    end
    assert_redirected_to RESULTS
    follow_redirect!
    assert_equal [ "Vue Leeds" ], followed
    assert_select "[data-cinema] button", "Unfollow"
  end

  test "later follows are the same guest's" do
    assert_difference -> { User.count }, 1 do
      [ :vue_leeds, :odeon_hull, :odeon_hull ].each { |name| follow cinemas(name) }
    end
    get "/cinemas"
    assert_equal [ "ODEON Hull", "Vue Leeds" ], followed
  end

  test "the guest cookie lasts 90 days, and is kept from scripts and other sites" do
    freeze_time
    follow cinemas(:vue_leeds)
    assert_match(/; expires=#{Regexp.escape(90.days.from_now.httpdate)}/i, guest_cookie_set)
    assert_match(/; httponly/i, guest_cookie_set)
    assert_match(/; samesite=lax/i, guest_cookie_set)
    assert_no_match(/; secure/i, guest_cookie_set)
  end

  test "over HTTPS the guest cookie is only ever sent over HTTPS" do
    https!
    follow cinemas(:vue_leeds)
    assert_match(/; secure/i, guest_cookie_set)
  end

  test "following a cinema we can't fetch, or that doesn't exist, makes no guest" do
    closed = cinemas(:vue_hull)
    closed.update!(active: false)
    assert_no_difference -> { User.count } do
      [ closed.id, 0 ].each do |id|
        post "/cinemas/#{id}/follow"
        assert_response :not_found
        assert_nil guest_cookie_set
      end
    end
  end

  test "a guest who has been deleted is a new visitor, and their next follow makes a new guest" do
    follow cinemas(:vue_leeds)
    old = viewer
    old.destroy!
    get "/cinemas"
    assert_response :success
    assert_empty followed

    assert_difference(-> { User.guests.count }, 1) { follow cinemas(:odeon_hull) }
    assert_not User.exists?(old.id)
    get "/cinemas"
    assert_equal [ "ODEON Hull" ], followed
  end

  test "a deleted guest is looked for once a request, and the new one is found on the same request" do
    follow cinemas(:vue_leeds)
    viewer.destroy!
    # Counts the looks that Rails' query cache answers too.
    queries = capture_notifications("sql.active_record") { get "/cinemas" }.map { |event| event.payload[:sql] }
    assert_equal 1, queries.grep(/"users"."guest" =/).size
    assert_nil viewer

    follow cinemas(:odeon_hull)
    assert_equal [ cinemas(:odeon_hull) ], viewer.followed_cinemas.to_a
  end

  # Deletes the viewer once a request has found them, as a move in another tab or the
  # nightly delete could.
  def vanishing(person)
    original = Cinema.method(:scrapable)
    Cinema.define_singleton_method(:scrapable) do
      User.find_by(id: person.id)&.destroy!
      original.call
    end
    yield
  ensure
    Cinema.define_singleton_method(:scrapable, original)
  end

  test "a guest deleted while following a cinema becomes one new guest, who follows it" do
    follow cinemas(:vue_leeds)
    old = viewer
    assert_no_difference(-> { User.guests.count }) do # one gone, one made
      vanishing(old) { follow cinemas(:odeon_hull), "Referer" => RESULTS }
    end
    assert_redirected_to RESULTS
    assert_not User.exists?(old.id)
    get "/cinemas"
    assert_equal [ "ODEON Hull" ], followed
  end

  test "a guest deleted while following a cinema that doesn't exist makes no new guest" do
    follow cinemas(:vue_leeds)
    assert_difference(-> { User.guests.count }, -1) do
      vanishing(viewer) { post "/cinemas/0/follow" }
    end
    assert_response :not_found
  end

  test "an account deleted while following a cinema makes no guest" do
    sign_in users(:jo)
    assert_no_difference(-> { User.guests.count }) do
      vanishing(users(:jo)) { follow cinemas(:odeon_hull) }
    end
    assert_response :not_found
    assert_nil guest_cookie_set
  end

  test "a guest can unfollow a cinema" do
    follow cinemas(:vue_leeds)
    follow cinemas(:odeon_hull)
    delete cinema_follow_path(cinemas(:vue_leeds)), headers: { "Referer" => RESULTS }
    assert_redirected_to RESULTS
    get "/cinemas"
    assert_equal [ "ODEON Hull" ], followed
  end

  test "a visitor unfollowing a cinema just goes back" do
    assert_no_difference [ -> { User.count }, -> { UserCinema.count } ] do
      delete cinema_follow_path(cinemas(:odeon_hull)), headers: { "Referer" => RESULTS }
    end
    assert_redirected_to RESULTS
    assert_nil guest_cookie_set
  end

  test "a guest following 30 cinemas is told that's the most without an account" do
    follow cinemas(:vue_leeds)
    guest = viewer
    29.times { |i| UserCinema.create!(user: guest, cinema: chains(:vue).cinemas.create!(name: "Vue #{i}", site_slug: "c#{i}")) }

    follow cinemas(:odeon_hull), "Referer" => RESULTS
    assert_redirected_to RESULTS
    assert_equal 30, guest.user_cinemas.count
    follow_redirect!
    assert_select "[data-flash=alert]", "You can follow up to 30 cinemas without an account. Sign up to follow more."
  end

  test "a guest following something is told where it's saved, and can sign up" do
    follow cinemas(:vue_leeds)
    get "/cinemas"
    assert_select "[data-guest-note]", "Saved in this browser only. Sign up to keep them." do
      assert_select "a[href='/users/sign_up']", "Sign up"
    end

    delete cinema_follow_path(cinemas(:vue_leeds))
    get "/cinemas"
    assert_select "[data-guest-note]", count: 0
  end

  test "visitors and accounts aren't told to sign up" do
    get "/cinemas"
    assert_select "[data-guest-note]", count: 0
    sign_in users(:sam)
    get "/cinemas"
    assert_equal [ "ODEON Hull" ], followed
    assert_select "[data-guest-note]", count: 0
  end
end
