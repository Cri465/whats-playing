require "test_helper"

class FilmsPageTest < ActionDispatch::IntegrationTest
  NOW = Time.zone.local(2027, 6, 1, 12) # British Summer Time, an hour ahead of UTC
  CREDIT = "This product uses the TMDB API but is not endorsed or certified by TMDB."

  setup do
    travel_to NOW
    # The fixture showing's time depends on when the fixtures were loaded.
    Showing.delete_all
    @user = users(:sam) # follows ODEON Hull
    @odeon, @vue = cinemas(:odeon_hull, :vue_hull)
    @vertigo, @alien = films(:vertigo, :alien)
  end

  def release(film) = film.releases.first || film.releases.create!(kind: "wide", starts_on: Date.new(2027, 6, 1))

  def show(film = @vertigo, at: Time.zone.local(2027, 6, 1, 19, 30), cinema: @odeon, **attrs)
    Showing.create!(release: release(film), cinema: cinema, starts_at: at, **attrs)
  end

  def open_wall(**params)
    sign_in @user
    get "/", params: params
    assert_response :success
  end

  def titles = css_select(".film-card__title").map(&:text)

  def queries(&)
    found = []
    record = ->(*, payload) { found << payload[:sql] unless payload[:name] == "SCHEMA" }
    ActiveSupport::Notifications.subscribed(record, "sql.active_record", &)
    found.size
  end

  test "signed-out visitors are sent to sign in" do
    get "/"
    assert_redirected_to new_user_session_path
  end

  test "shows each film once, most showings first, under a heading and above your cinemas" do
    @user.follow(@vue)
    show(@alien)
    show(at: Time.zone.local(2027, 6, 1, 14))
    show(cinema: @vue)
    open_wall

    assert_equal [ "Vertigo", "Alien" ], titles
    assert_select "main h1", "What's on today"
    assert_select "main ul.film-wall > li.film-card", count: 2
    assert_select ".wall-page__cinemas", /ODEON Hull, Vue Hull/
    assert_select ".wall-page__cinemas a[href='/cinemas']", "Change cinemas"
  end

  test "a poster links to the film's times and holds the image and the title" do
    @vertigo.update!(poster_path: "/abc.jpg")
    show
    open_wall

    assert_select "a.film-card__link[href='/films/#{@vertigo.id}?day=2027-06-01']" do
      assert_select "img[alt=''][referrerpolicy='no-referrer'][src='https://image.tmdb.org/t/p/w342/abc.jpg']"
      assert_select "img[srcset=?]", Film::POSTER_WIDTHS.map { |width| "https://image.tmdb.org/t/p/w#{width}/abc.jpg #{width}w" }.join(", ")
      assert_select "img[sizes]"
      assert_select ".film-card__title", "Vertigo"
    end
    assert_select ".film-card__poster--tile", count: 0
  end

  test "a film with no poster, or an unsafe path, has a tile with its title" do
    @alien.update_columns(poster_path: "https://evil.example.com/x.jpg")
    show
    show(@alien)
    open_wall

    assert_select "a.film-card__link .film-card__poster--tile .film-card__title", count: 2
    assert_select "img", count: 0
    assert_no_match "evil.example.com", response.body
  end

  test "posters after the first six load when scrolled near" do
    8.times do |i|
      film = Film.create!(title: "Film #{i}", poster_path: "/#{i}.jpg")
      show(film)
    end
    open_wall

    assert_select "img", count: 8
    assert_select "img[loading=lazy]", count: 2
    assert_select "li.film-card:nth-of-type(-n+6) img[loading=lazy]", count: 0
  end

  test "the caption gives the certificate, the one cinema, the London times and labels" do
    @vertigo.update!(certificate: "12A")
    show(at: Time.utc(2027, 6, 1, 21), formats: [ "subtitled", "iSense" ])
    show(at: Time.zone.local(2027, 6, 1, 13, 10), formats: [ "audio described" ])
    open_wall

    assert_select ".film-card__certificate", "12A"
    assert_select ".film-card__cinemas", "ODEON Hull"
    assert_select ".film-card__times", "13:10 to 22:00"
    assert_select ".film-card .label", count: 3
    assert_select ".film-card .label", text: "Subtitled"
    assert_select ".film-card .label", text: "iSense"
    assert_select ".film-card .label .visually-hidden", "Audio described"
  end

  test "the caption counts several cinemas, gives one time once and leaves out what isn't there" do
    @user.follow(@vue)
    show
    show(cinema: @vue)
    open_wall

    assert_select ".film-card__cinemas", "2 cinemas"
    assert_select ".film-card__times", "19:30"
    assert_select ".film-card__certificate, .film-card .labels", count: 0
  end

  test "text from chains and TMDB is escaped" do
    @vertigo.update!(title: "<script>x()</script>", certificate: "<b>18</b>")
    @odeon.update!(name: "<img src=x>")
    show(formats: [ "<i>35mm</i>" ])
    open_wall

    assert_select ".film-card__title", "<script>x()</script>"
    assert_select ".film-card__cinemas", "<img src=x>"
    assert_select ".label", "<i>35mm</i>"
    assert_select "main script, main img, main i, main b", count: 0
  end

  test "gives only the cinemas you follow" do
    show(@alien, cinema: @vue)
    show
    open_wall

    assert_equal [ "Vertigo" ], titles
  end

  test "the day and filter in the address are kept by the poster links" do
    show(at: Time.zone.local(2027, 6, 2, 17))
    show(@alien, at: Time.zone.local(2027, 6, 2, 17), formats: [ "subtitled" ])
    open_wall day: "2027-06-02", only: "subtitled"

    assert_equal [ "Alien" ], titles
    assert_select "h1", "What's on Wednesday 2 June"
    assert_select "a.film-card__link[href='/films/#{@alien.id}?day=2027-06-02&only=subtitled']"
  end

  test "junk, nested and impossible parameters mean today and everything" do
    show
    sign_in @user
    [ "day=junk", "day=2027-02-30", "day=2027-05-31", "day=2028-06-01", "day[]=2027-06-02", "day[x]=1", "day=%00",
      "only=junk", "only[]=premium", "only[x]=1" ].each do |query|
      get "/?#{query}"
      assert_response :success, query
      assert_select "h1", { text: "What's on today" }, query
      assert_equal [ "Vertigo" ], titles, query
    end
  end

  test "the furthest day that can be asked for is 365 days ahead" do
    show(at: Time.zone.local(2028, 5, 31, 19))
    open_wall day: "2028-05-31"

    assert_equal [ "Vertigo" ], titles
  end

  test "following nothing links to finding cinemas" do
    @user = users(:jo)
    open_wall

    assert_select "p", /You aren't following any cinemas yet\./
    assert_select "a[href='/cinemas']", "Find cinemas"
    assert_select ".film-wall, .wall-page__cinemas, .wall-page__empty", count: 0
  end

  test "when nothing is left today it says so and offers tomorrow" do
    show
    travel_to Time.zone.local(2027, 6, 1, 23)
    open_wall only: "premium"

    assert_select ".wall-page__empty", /Nothing more is showing at your cinemas today\./
    assert_select ".wall-page__empty a[href=?]", "/?day=2027-06-02&only=premium", "See tomorrow"
    assert_select ".film-wall", count: 0
  end

  test "an empty later day offers the day after it, but not past the last one" do
    open_wall day: "2027-06-05"
    assert_select ".wall-page__empty", /Nothing is showing at your cinemas on Saturday 5 June\./
    assert_select ".wall-page__empty a[href=?]", "/?day=2027-06-06", "See the next day"

    open_wall day: "2028-05-31"
    assert_select ".wall-page__empty"
    assert_select ".wall-page__empty a", count: 0
  end

  test "credits TMDB, following or not" do
    open_wall
    assert_select "footer", text: /#{Regexp.escape(CREDIT)}/
    sign_out @user
    @user = users(:jo)
    open_wall
    assert_select "footer", text: /#{Regexp.escape(CREDIT)}/
  end

  test "more showings take no more queries" do
    show
    open_wall # the visit's refresh
    one = queries { get "/" }
    @user.follow(@vue)
    show(@alien, cinema: @vue)
    show(at: Time.zone.local(2027, 6, 1, 21))

    assert_equal one, queries { get "/" }
  end
end
