require "test_helper"

class PlacesTest < ActionDispatch::IntegrationTest
  setup { sign_in users(:jo) }

  def options = css_select("li[role=option]")

  test "signed-out visitors are sent to sign in" do
    sign_out users(:jo)
    get "/places", params: { q: "hull" }
    assert_redirected_to new_user_session_path
  end

  test "a signed-out request from a script is refused, and isn't where signing in returns to" do
    sign_out users(:jo)
    get "/places", params: { q: "hull" }, xhr: true
    assert_response :unauthorized
    assert_nil session["user_return_to"]
  end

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
end
