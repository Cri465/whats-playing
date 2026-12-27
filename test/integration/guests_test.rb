require "test_helper"

# People using the site without an account, remembered by a cookie.
class GuestsTest < ActionDispatch::IntegrationTest
  def followed = css_select("[data-followed] [data-name]").map(&:text)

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
end
