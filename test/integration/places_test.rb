require "test_helper"

class PlacesTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  def options = css_select("li[role=option]")

  test "typed text gets the matching places as list options, without a page around them" do
    get "/places", params: { q: "hul" }
    assert_response :success
    assert_equal [ "Kingston upon Hull, England" ], options.map { |option| option.text.strip }
    assert_select "li#place-option-0[role=option][aria-selected=false]" \
      "[data-latitude='53.7446'][data-longitude='-0.33525'][data-place='Kingston upon Hull, England']"
    assert_no_match(/<html/, response.body)
  end

  test "each option has its own id, largest place first" do
    get "/places", params: { q: "leeds" }
    assert_equal [ "place-option-0", "place-option-1" ], options.map { |option| option["id"] }
    assert_equal [ "Leeds, England", "Leeds, Kent" ], options.map { |option| option["data-place"] }
  end

  test "text that is short, odd or a postcode gets no options, and nothing is looked up" do
    [ "", "q=h", "q[a]=1", "q[]=hull", "q=%00", "q=%25%25", "q=__", "q=HU1+2PQ", "q=#{'x' * 5_000}" ].each do |query|
      get "/places?#{query}"
      assert_response :success, query.first(40)
      assert_empty options, query.first(40)
    end
    assert_not_requested :get, /api\.postcodes\.io/
  end

  test "a place name is shown as plain text" do
    places(:hull).update!(name: "Hull <script>alert(1)</script>")
    get "/places", params: { q: "hull" }
    assert_select "li script", count: 0
    assert_select "li[role=option]", text: /<script>alert\(1\)<\/script>/
  end

  test "what was typed stays out of the logs" do
    log = logged { get "/places?q=hull" }
    assert_includes log, "/places"
    assert_no_match(/hull/i, log)
  end

  # One arriving after signing out would bring back the account's session, and after
  # signing up or in the guest's cookie.
  test "a reply sets no cookies and saves no visit for a guest, but the next page does" do
    post cinema_follow_path(cinemas(:vue_leeds))
    guest = viewer
    suggests_without_a_visit

    assert_enqueued_with(job: Showings::RefreshCinemaJob) { get "/cinemas" }
    assert_equal guest, viewer
    assert_equal Time.current, guest.reload.last_visited_at
    assert_match(/^guest=/, Array(response.headers["Set-Cookie"]).join("\n"))
  end

  test "a reply sets no cookies and saves no visit for an account, but the next page does" do
    users(:jo).follow(cinemas(:vue_leeds))
    sign_in users(:jo)
    suggests_without_a_visit

    assert_enqueued_with(job: Showings::RefreshCinemaJob) { get "/cinemas" }
    assert_equal users(:jo), viewer
    assert_equal Time.current.to_i, session[:refreshed_at]
  end

  # Asks for places 31 minutes after a page, with a stale cinema followed.
  def suggests_without_a_visit
    get "/cinemas"
    freeze_time
    travel 31.minutes
    Cinema.update_all(refresh_attempted_at: nil)

    assert_no_enqueued_jobs { get "/places", params: { q: "hul" } }
    assert_equal [ "Kingston upon Hull, England" ], options.map { |option| option["data-place"] }
    assert_nil response.headers["Set-Cookie"]
  end
end
