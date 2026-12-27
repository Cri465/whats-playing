require "test_helper"

class FilmsPageTest < ActionDispatch::IntegrationTest
  NOW = Time.zone.local(2027, 6, 1, 12) # British Summer Time, an hour ahead of UTC
  CREDIT = "This website uses TMDB and the TMDB APIs but is not endorsed, certified, or otherwise approved by TMDB."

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
    assert_equal [ "ODEON Hull", "Vue Hull" ], css_select(".wall-page__cinemas ul[aria-label='Your cinemas'] .wall-page__cinema").map(&:text)
    assert_select ".wall-page__cinemas > a[href='/cinemas']", "Change cinemas" # Beside the list, so it can't scroll away.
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

  test "each poster is followed by a closed row to open its times in" do
    show
    show(@alien)
    open_wall

    assert_select "ul.film-wall[data-controller=film-wall] > li", count: 4
    [ @vertigo, @alien ].each do |film|
      assert_select "a.film-card__link[aria-controls=film_#{film.id}_times][data-film-wall-target=link][data-turbo-prefetch=false]"
      assert_select "li#film_#{film.id} + li.film-panel[hidden]", count: 1 do
        assert_select "button[type=button]", "Close"
        assert_select "turbo-frame#film_#{film.id}_times[target=_top]:not([src])", count: 1, text: ""
      end
    end
  end

  test "the wall hears replies, refusals and Turbo saving the page" do
    show
    open_wall

    { "turbo:before-fetch-response" => "replied", "turbo:frame-missing" => "missing", "turbo:before-cache@document" => "leave" }.each do |event, action|
      assert_select "ul.film-wall[data-action~='#{event}->film-wall##{action}']", count: 1
    end
  end

  test "loading times ahead waits for the whole page to load" do
    show
    open_wall

    assert_select "ul.film-wall[data-action~='load@window->film-wall#watch']", count: 1
    assert_select ".film-panel turbo-frame[src]", count: 0
  end

  test "the wall holds one message for times that can't be loaded, not shown until needed" do
    show
    show(@alien)
    open_wall

    assert_select "ul.film-wall > template[data-film-wall-target=problem]", count: 1 do
      assert_select "p.film-panel__problem[role=alert]", /\ACouldn't load the times\.\s+Try again\.\z/
      assert_select "button[type=button][data-action='film-wall#retry']", "Try again"
    end
    assert_select ".film-panel [role=alert], .film-card__link[aria-busy]", count: 0
  end

  test "a poster's row has the frame its times page answers with" do
    show
    open_wall
    frame = css_select(".film-panel turbo-frame").first
    get css_select("a.film-card__link").first["href"], headers: { "Turbo-Frame" => frame["id"] }

    assert_select "turbo-frame##{frame["id"]} .showtime__time", "19:30"
  end

  test "without JavaScript a poster is a plain link and there's no Close on the film's own page" do
    show
    open_wall
    assert_select "a.film-card__link[data-turbo-frame], a.film-card__link[target], a.film-card__link[aria-expanded]", count: 0

    get css_select("a.film-card__link").first["href"]
    assert_select "main button", count: 0
  end

  test "a film has the same tile colour under its poster, in its row and on its own page" do
    show
    show(@alien)
    open_wall

    [ @vertigo, @alien ].each do |film|
      style = "--tile: #{FilmsHelper::TILE_COLOURS[film.id % 14]}"
      assert_select "li#film_#{film.id}[style='#{style}'] + li.film-panel[style='#{style}']", count: 1
    end

    get css_select("a.film-card__link").last["href"]
    film = Film.find_by!(title: css_select("h1").text)
    assert_select "article.film-times[style='--tile: #{FilmsHelper::TILE_COLOURS[film.id % 14]}']"
  end

  test "a film with no poster, or an unsafe path, has a tile with its title" do
    @alien.update_columns(poster_path: "https://evil.example.com/x.jpg")
    show
    show(@alien)
    open_wall

    assert_select "a.film-card__link .film-card__poster--tile .film-card__title", count: 2
    assert_select ".film-wall img", count: 0
    assert_no_match "evil.example.com", response.body
  end

  test "posters after the first six load when scrolled near" do
    8.times do |i|
      film = Film.create!(title: "Film #{i}", poster_path: "/#{i}.jpg")
      show(film)
    end
    open_wall

    assert_select ".film-wall img", count: 8
    assert_equal [ nil ] * 6 + [ "lazy" ] * 2, css_select("li.film-card img").map { |image| image["loading"] }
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
    assert_select ".film-card .label--quiet", count: 1, text: /AD/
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

  test "repeats, unknown names and stray commas in the filters are dropped" do
    show(premium_screen: true)
    show(@alien, premium_screen: true, formats: [ "subtitled" ])

    [ "premium,subtitled", "subtitled,junk,,premium,subtitled" ].each do |only|
      open_wall only: only

      assert_equal [ "Alien" ], titles, only
      assert_select "a.film-card__link[href=?]", "/films/#{@alien.id}?day=2027-06-01&only=premium%2Csubtitled"
      assert_select "a.days__day[href=?]", "/?day=2027-06-02&only=premium%2Csubtitled", "Wed 2"
    end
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
    open_wall

    assert_select ".wall-page__empty", /Nothing more is showing at your cinemas today\./
    assert_select ".wall-page__empty a[href=?]", "/?day=2027-06-02", "See tomorrow"
    assert_select ".film-wall", count: 0
  end

  test "when only the filters match nothing it names them, and offers to clear them or see the next day" do
    show(@alien) # a wide release; Vertigo's fixture one is a re-release
    { "premium" => "Premium screens", "subtitled" => "Subtitled", "audio_described" => "Audio described",
      "re_release" => "Re-releases", "premium,subtitled" => "Premium screens and Subtitled" }.each do |only, words|
      open_wall only: only
      assert_select ".wall-page__empty", /\A\s*Nothing at your cinemas today matches #{words}\./
      assert_select ".wall-page__empty a[href=?]", "/", "Clear filters"
      assert_select ".wall-page__empty a[href=?]", "/?#{{ day: "2027-06-02", only: only }.to_query}", "See tomorrow"

      open_wall day: "2027-06-05", only: only
      assert_select ".wall-page__empty", /\A\s*Nothing at your cinemas on Saturday 5 June matches #{words}\./
      assert_select ".wall-page__empty a[href=?]", "/?day=2027-06-05", "Clear filters"
    end
  end

  test "with no filters there are none to clear" do
    open_wall

    assert_select ".wall-page__empty a", text: "Clear filters", count: 0
  end

  test "an empty later day offers the day after it, but not past the last one" do
    open_wall day: "2027-06-05"
    assert_select ".wall-page__empty", /Nothing is showing at your cinemas on Saturday 5 June\./
    assert_select ".wall-page__empty a[href=?]", "/?day=2027-06-06", "See the next day"

    open_wall day: "2028-05-31"
    assert_select ".wall-page__empty"
    assert_select ".wall-page__empty a", count: 0
  end

  test "credits TMDB with its logo, following or not" do
    [ @user, users(:jo) ].each do |user|
      @user = user
      open_wall
      assert_select "footer", count: 1, text: CREDIT do
        assert_select "img[src^='/assets/tmdb-'][alt=TMDB]", count: 1
      end
      sign_out user
    end
  end

  test "a film's own page credits TMDB too, but not inside the row on the wall" do
    show
    sign_in @user
    get "/films/#{@vertigo.id}"
    assert_select "footer", count: 1, text: CREDIT do
      assert_select "img[src^='/assets/tmdb-'][alt=TMDB]", count: 1
    end
    assert_select "turbo-frame footer", count: 0

    get "/films/#{@vertigo.id}", headers: { "Turbo-Frame" => "film_#{@vertigo.id}_times" }
    assert_select "turbo-frame .showtime"
    assert_select "turbo-frame footer", count: 0
  end

  # The text of each square in the day row, gaps included.
  def day_row = css_select("nav.days li").map { |item| item.text.strip }

  def first_fortnight = [ "Today" ] + (Date.new(2027, 6, 2)..Date.new(2027, 6, 14)).map { |day| day.strftime("%a %-d") }

  test "the day row shows the next 14 days even with nothing on" do
    open_wall

    assert_equal first_fortnight, day_row
    assert_select "nav.days[aria-label=Days] a.days__day", count: 14
    assert_select "a.days__day[href=?]", "/", "Today"
    assert_select "a.days__day[href=?]", "/?day=2027-06-02", "Wed 2"
    assert_select ".days__gap", count: 0
  end

  test "later days appear only with something on, with a square at each gap and the month after it" do
    [ [ 6, 15 ], [ 6, 20 ], [ 7, 1 ], [ 7, 2 ] ].each { |month, day| show(at: Time.zone.local(2027, month, day, 19)) }
    show(cinema: @vue, at: Time.zone.local(2027, 6, 25, 19)) # not followed
    open_wall

    assert_equal first_fortnight + [ "Tue 15", "…", "Sun 20 Jun", "…", "Thu 1 Jul", "Fri 2" ], day_row
    assert_select "nav.days li.days__gap[aria-hidden=true]", count: 2
    assert_select ".days__gap a, .days__gap [tabindex]", count: 0
  end

  test "the month is added on the 1st" do
    travel_to Time.zone.local(2027, 6, 25, 12)
    open_wall

    assert_equal [ "Wed 30", "Thu 1 Jul", "Fri 2" ], day_row[5, 3]
  end

  test "a showing just after midnight puts the next day in the row, and none past a year ahead" do
    show(at: Time.utc(2027, 6, 20, 23, 30))
    show(at: Time.zone.local(2028, 7, 1, 19))
    open_wall

    assert_equal first_fortnight + [ "…", "Mon 21 Jun" ], day_row
  end

  test "the chosen day is in the row and marked, with or without anything on" do
    open_wall day: "2027-06-03"
    assert_select "a.days__day[aria-current]", count: 1, text: "Thu 3"

    open_wall day: "2027-08-10"
    assert_equal first_fortnight + [ "…", "Tue 10 Aug" ], day_row
    assert_select "a.days__day[aria-current]", count: 1, text: "Tue 10 Aug"

    open_wall
    assert_select "a.days__day[aria-current]", count: 1, text: "Today"
  end

  test "offers each filter, marking the one in use" do
    open_wall

    assert_equal [ "All showings", "Premium screens", "Subtitled", "Audio described", "Re-releases" ], css_select("nav.filters a").map(&:text)
    assert_select "nav.filters a[aria-current]", count: 1, text: "All showings"
    assert_select "nav.filters a[href=?]", "/", "All showings"
    assert_select "nav.filters a[href=?]", "/?only=audio_described", "Audio described"

    open_wall only: "subtitled"
    assert_select "nav.filters a[aria-current=true]", count: 1, text: "Subtitled"

    open_wall only: "premium,audio_described"
    assert_equal [ "Premium screens", "Audio described" ], css_select("nav.filters a[aria-current=true]").map(&:text)
  end

  test "a filter's link adds it to those chosen, or takes it off, keeping the day" do
    open_wall day: "2027-06-03", only: "subtitled"

    { "All showings" => "/?day=2027-06-03",
      "Premium screens" => "/?day=2027-06-03&only=premium%2Csubtitled",
      "Subtitled" => "/?day=2027-06-03",
      "Audio described" => "/?day=2027-06-03&only=subtitled%2Caudio_described",
      "Re-releases" => "/?day=2027-06-03&only=subtitled%2Cre_release" }.each do |label, href|
      assert_select "nav.filters a[href=?]", href, label
    end

    open_wall only: "premium,subtitled"
    assert_select "nav.filters a[href=?]", "/?only=subtitled", "Premium screens"
    assert_select "nav.filters a[href=?]", "/?only=premium", "Subtitled"
  end

  test "day links keep the filter and filter links keep the day" do
    open_wall day: "2027-06-03", only: "premium"

    assert_select "a.days__day[href=?]", "/?only=premium", "Today"
    assert_select "a.days__day[href=?]", "/?day=2027-06-04&only=premium", "Fri 4"
    assert_select "nav.filters a[href=?]", "/?day=2027-06-03", "All showings"
    assert_select "nav.filters a[href=?]", "/?day=2027-06-03&only=premium%2Csubtitled", "Subtitled"
  end

  test "later days follow the filter, and changing it on a far day keeps that day" do
    show(at: Time.zone.local(2027, 7, 1, 19), formats: [ "subtitled" ])
    show(at: Time.zone.local(2027, 8, 1, 19))

    open_wall only: "subtitled"
    assert_equal first_fortnight + [ "…", "Thu 1 Jul" ], day_row

    open_wall day: "2027-08-01", only: "subtitled"
    assert_equal first_fortnight + [ "…", "Thu 1 Jul", "…", "Sun 1 Aug" ], day_row
    assert_select "nav.filters a[href=?]", "/?day=2027-08-01", "All showings"
  end

  test "following nothing offers no days or filters" do
    @user = users(:jo)
    open_wall

    assert_select "nav.days, nav.filters", count: 0
  end

  test "admins are told how many titles are unmatched, following or not" do
    FilmAlias.create!(raw_title: "Mystery One")
    FilmAlias.create!(raw_title: "Mystery Two")
    FilmAlias.create!(raw_title: "Matched", film: @vertigo)
    @user = users(:ada)
    open_wall
    assert_select "[data-unmatched-count]", "2"

    @user.follow(@odeon)
    open_wall
    assert_select "[data-unmatched-count]", "2"
  end

  test "others aren't told about unmatched titles" do
    FilmAlias.create!(raw_title: "Mystery One")
    open_wall
    assert_select "[data-unmatched-count]", count: 0
  end

  test "admins see no unmatched count at zero" do
    FilmAlias.create!(raw_title: "Matched", film: @vertigo)
    @user = users(:ada)
    open_wall
    assert_select "[data-unmatched-count]", count: 0
  end

  test "more showings take no more queries" do
    show
    open_wall # the visit's refresh
    one = queries { get "/" }
    @user.follow(@vue)
    show(@alien, cinema: @vue)
    show(at: Time.zone.local(2027, 6, 1, 21))
    show(at: Time.zone.local(2027, 8, 1, 21))

    assert_equal one, queries { get "/" }
  end
end
