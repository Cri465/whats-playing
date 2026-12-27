require "test_helper"

class CinemasPageTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:jo)
    sign_in @user
  end

  def listed = css_select("[data-cinema] [data-name]").map(&:text)

  test "searching needs no account" do
    sign_out @user
    get "/cinemas"
    assert_response :success
    assert_select "[data-followed]", count: 0
    get "/cinemas", params: { q: "hull" }
    assert_equal [ "Vue Hull", "ODEON Hull" ], listed
    assert_select "[data-cinema] button", { count: 2, text: "Follow" }
  end

  test "before a search there is just the form" do
    get "/cinemas"
    assert_response :success
    assert_select "form[method=get][action='/cinemas']" do
      assert_select "input[name=q][placeholder='Search for location']"
      assert_select "input[name=radius][value='10']"
    end
    assert_empty listed
    assert_select "[data-message]", count: 0
  end

  test "the form can be filled from the browser's location" do
    get "/cinemas"
    assert_select "form[data-controller=location]" do
      assert_select "button[type=button][data-action='location#locate']", text: "Use my location"
      assert_select "[data-location-target]", 5
    end
  end

  test "places are suggested under the search box" do
    get "/cinemas"
    assert_select "form[data-controller=location][data-action~='suggestions:pick->location#pick']" do
      assert_select "[data-controller=suggestions][data-suggestions-url-value='/places']" \
        "[data-action~='submit@window->suggestions#close:capture'][data-action~='turbo:before-cache@window->suggestions#close']" do
        assert_select "input[name=q][type=search][autocomplete=off][role=combobox][aria-autocomplete=list]" \
          "[aria-controls=place-suggestions][aria-expanded=false]" \
          "[data-location-target=text][data-suggestions-target=input]" \
          "[data-action~='input->suggestions#input'][data-action~='blur->suggestions#close'][data-action~='keydown.esc->suggestions#escape']"
        assert_select "ul#place-suggestions[role=listbox][aria-label=Places][hidden][data-suggestions-target=list]" \
          "[data-action~='mousedown->suggestions#keepFocus'][data-action~='click->suggestions#choose']:empty"
      end
      assert_select "[data-location-target]", 5
    end
  end

  test "suggestions can be chosen with the keyboard" do
    get "/cinemas"
    assert_select "input[role=combobox]" \
      "[data-action~='keydown.down->suggestions#next'][data-action~='keydown.up->suggestions#previous']" \
      "[data-action~='keydown.enter->suggestions#enter']"
  end

  test "the map starts at the chosen point, if there is one" do
    get "/cinemas"
    assert_select "head link[rel=stylesheet][href*=leaflet]"
    assert_select "form p", text: "Or click the map to choose a point."
    assert_select "form [data-controller=map]:not([data-map-latitude-value])"
    get "/cinemas", params: { lat: "53.74", lng: "-0.34" }
    assert_select "form [data-controller=map][data-map-latitude-value='53.74'][data-map-longitude-value='-0.34']"
  end

  test "a place with one match lists its cinemas with their distances" do
    get "/cinemas", params: { q: "hull" }
    assert_select "h2", text: "Cinemas within 10 miles of Kingston upon Hull, England"
    assert_equal [ "Vue Hull", "ODEON Hull" ], listed
    assert_select "[data-cinema]", text: /Vue Hull.*0\.2 mi/m
    assert_select "[data-cinema]", text: /ODEON Hull.*0\.7 mi/m
    assert_select "input[name=q][value=hull]"
    assert_select "[data-locations]", count: 0
  end

  test "the best match is used, and the others are offered as links that keep the radius" do
    get "/cinemas", params: { q: "leeds", radius: "80" }
    assert_select "h2", text: "Cinemas within 80 miles of Leeds, England"
    assert_equal [ "Vue Leeds", "ODEON Hull", "Vue Hull" ], listed
    assert_select "h2", text: "Or did you mean"
    links = css_select("[data-locations] a")
    assert_equal [ "Leeds, Kent" ], links.map(&:text)

    get links.first["href"]
    assert_select "h2", text: "Cinemas within 80 miles of Leeds, Kent"
    assert_select "input[name=radius][value='80']"
  end

  test "several guesses are offered as links, with no cinemas listed" do
    get "/cinemas", params: { q: "leed" }
    assert_empty listed
    assert_select "h2", text: "Which one?"
    assert_equal [ "Leeds, England", "Leeds, Kent" ], css_select("[data-locations] a").map(&:text)
    assert_select "[data-message]", count: 0
  end

  test "a chosen point is kept when only the radius changes, and new search text replaces it" do
    get "/cinemas", params: { lat: "53.74", lng: "-0.34", place: "Chosen point" }
    assert_equal [ "Vue Hull", "ODEON Hull" ], listed
    assert_select "input[type=hidden][name=lat][value='53.74']"
    assert_select "input[type=hidden][name=lng][value='-0.34']"
    assert_select "input[type=hidden][name=place][value='Chosen point']"

    get "/cinemas", params: { q: "hull", lat: "53.80", lng: "-1.55", place: "Chosen point" }
    assert_select "h2", text: "Cinemas within 10 miles of Kingston upon Hull, England"
    assert_equal [ "Vue Hull", "ODEON Hull" ], listed
  end

  test "a point without a name still works, and a name is shown as plain text" do
    get "/cinemas", params: { lat: "53.74", lng: "-0.34" }
    assert_select "h2", text: "Cinemas within 10 miles of the chosen point"
    get "/cinemas", params: { lat: "53.74", lng: "-0.34", place: "<script>alert(1)</script>" }
    assert_select "h2 script", count: 0
    assert_select "h2", text: /<script>/
  end

  def shown_message = css_select("[data-message]").text.strip

  test "says when nothing matches, and when no cinema is near" do
    get "/cinemas", params: { q: "Zzyzx" }
    assert_equal "No UK place or postcode matches that.", shown_message
    get "/cinemas", params: { lat: "57.0", lng: "-7.0" }
    assert_equal "There are no cinemas within 10 miles.", shown_message
  end

  test "says when postcodes can't be looked up, while places still can" do
    stub_request(:get, /api\.postcodes\.io/).to_timeout
    get "/cinemas", params: { q: "HU1 2PQ" }
    assert_response :success
    assert_equal "Postcode search isn't available right now. Try a town or city.", shown_message
    get "/cinemas", params: { q: "hull" }
    assert_equal [ "Vue Hull", "ODEON Hull" ], listed
  end

  test "a point that can't exist is refused with a message" do
    [ { lat: "abc", lng: "1" }, { lat: "91", lng: "0" }, { lat: "53" }, { lat: "", lng: "" }, { lat: { a: 1 }, lng: { a: 1 } } ].each do |point|
      get "/cinemas", params: point
      assert_response :success, point.inspect
      assert_equal "That point can't be searched.", shown_message, point.inspect unless point.values.all?("")
      assert_empty listed
    end
  end

  test "odd search text gives a normal page" do
    [ "q[a]=1", "q[]=x", "q=%00", "q=%25", "q=#{'x' * 5_000}", "radius[a]=1&q=leeds", "place[a]=1&lat=53.74&lng=-0.34" ].each do |query|
      get "/cinemas?#{query}"
      assert_response :success, query.first(40)
    end
  end

  test "your cinemas are listed by name, each with a way to unfollow it, without searching" do
    get "/cinemas"
    assert_select "[data-followed]", count: 0
    assert_select "h2", text: "Your cinemas", count: 0

    closed = cinemas(:odeon_hull)
    [ cinemas(:vue_leeds), closed ].each { |cinema| @user.follow(cinema) }
    closed.update!(active: false)
    get "/cinemas"
    assert_select "h2", text: "Your cinemas"
    assert_equal [ "ODEON Hull", "Vue Leeds" ], css_select("[data-followed] [data-name]").map(&:text)
    assert_equal [ "Unfollow ODEON Hull", "Unfollow Vue Leeds" ], css_select("[data-followed] button").map { _1["aria-label"] }

    delete cinema_follow_path(closed), headers: { "Referer" => "http://www.example.com/cinemas" }
    follow_redirect!
    assert_equal [ "Vue Leeds" ], css_select("[data-followed] [data-name]").map(&:text)
    assert_empty listed
  end

  test "your cinemas are still listed when a search fails" do
    @user.follow(cinemas(:vue_leeds))
    get "/cinemas?lat=999&lng=0"
    assert_select "[data-message]"
    assert_select "[data-followed]", count: 1
  end

  test "the page and the listings link to each other, and the data is credited" do
    get "/cinemas"
    assert_select "a[href='/']", "What's on at your cinemas"
    assert_select "footer a[href='https://www.geonames.org/']", text: "GeoNames"
    assert_select "footer a[href='https://creativecommons.org/licenses/by/4.0/']"
    get "/"
    assert_select "p", text: "Find cinemas near you and follow them to see what's on."
    assert_select "main form[action='/cinemas']"
    @user.follow(cinemas(:vue_leeds))
    get "/"
    assert_select "a[href='/cinemas']", text: "Change cinemas"
  end

  test "what was searched for, and where, stays out of the logs" do
    log = logged do
      get "/cinemas", params: { q: "hull", radius: "12" }
      get "/cinemas", params: { lat: "53.7412", lng: "-0.3487", place: "My house" }
      post cinema_follow_path(cinemas(:vue_leeds)), headers: { "Referer" => "http://www.example.com/cinemas?lat=53.7412&lng=-0.3487&place=My+house" }
    end
    assert_includes log, "/cinemas"
    assert_match(/radius.*12/, log)
    [ /hull/i, /53\.74/, /0\.34/, /my.house/i ].each { |private_detail| assert_no_match(private_detail, log) }
  end
end
