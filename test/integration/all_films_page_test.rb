require "test_helper"

class AllFilmsPageTest < ActionDispatch::IntegrationTest
  NOW = Time.zone.local(2027, 6, 1, 12) # British Summer Time, an hour ahead of UTC

  setup do
    travel_to NOW
    # The fixture showing's time depends on when the fixtures were loaded.
    Showing.delete_all
    @user = users(:sam) # follows ODEON Hull
    @odeon, @vue = cinemas(:odeon_hull, :vue_hull)
    @vertigo, @alien, @hamlet = films(:vertigo, :alien, :hamlet)
  end

  # Vertigo's fixture release is a re-release, and the others' are not.
  def release(film) = film.releases.first || film.releases.create!(kind: "wide", starts_on: Date.new(2027, 6, 1))

  def show(film, month, day, hour = 19, min = 0, cinema: @odeon, **attrs)
    Showing.create!(release: release(film), cinema: cinema, starts_at: Time.zone.local(2027, month, day, hour, min), **attrs)
  end

  def open_films(**params)
    sign_in @user
    get "/films", params: params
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
    get "/films"
    assert_redirected_to new_user_session_path
  end

  test "shows each film once whatever its days, most showings first, then by title" do
    show(@vertigo, 6, 2)
    show(@hamlet, 6, 1)
    show(@hamlet, 7, 9)
    show(@hamlet, 9, 30)
    show(@alien, 12, 1)
    show(@alien, 6, 1, 11) # started
    open_films

    assert_equal [ "Hamlet", "Alien", "Vertigo" ], titles
    assert_select "main h1", "All films"
    assert_select "title", "All films"
    assert_select "main ul.film-wall > li.film-card", count: 3
    assert_select "nav.days, .wall-page__cinemas", count: 0
  end

  test "gives only the cinemas you follow" do
    show(@alien, 6, 2, cinema: @vue)
    show(@vertigo, 6, 2)
    open_films

    assert_equal [ "Vertigo" ], titles
  end

  test "a poster opens to the film's days, keeping the filters" do
    show(@alien, 6, 2, formats: [ "subtitled" ])
    show(@vertigo, 6, 2)

    open_films only: "subtitled"
    assert_equal [ "Alien" ], titles
    assert_select "a.film-card__link[href='/films/#{@alien.id}/days?only=subtitled']", count: 1

    open_films
    assert_select "a.film-card__link[href='/films/#{@alien.id}/days']", count: 1
    frame = css_select("li#film_#{@alien.id} + li.film-panel[hidden] > turbo-frame").first
    get "/films/#{@alien.id}/days", headers: { "Turbo-Frame" => frame["id"] }
    assert_select "turbo-frame##{frame["id"]} .showtime__time", "19:00"
  end

  test "a film with nothing for 7 days says when it's from, by London's days" do
    show(@vertigo, 6, 7, 23, 59)
    show(@alien, 6, 8, 0, 0)
    show(@alien, 9, 1)
    open_films

    assert_equal [ "Alien", "Vertigo" ], titles
    assert_select ".film-card__from", count: 1
    # Nothing else says it, so it isn't hidden from screen readers as the title is.
    assert_select "li#film_#{@alien.id} > .film-card__caption + p.film-card__from:not([aria-hidden])", "From 8 Jun"
  end

  test "the date a film is from goes by the showings that match the filters" do
    show(@alien, 6, 1)
    show(@alien, 7, 13, formats: [ "subtitled" ])

    open_films
    assert_select ".film-card__from", count: 0
    open_films only: "subtitled"
    assert_select ".film-card__from", "From 13 Jul"
  end

  test "the home page doesn't say when a film is from, however far the day" do
    show(@alien, 7, 13)
    sign_in @user
    get "/", params: { day: "2027-07-13" }

    assert_equal [ "Alien" ], titles
    assert_select ".film-card__from", count: 0
  end

  test "offers each filter, added or taken off by its link" do
    show(@vertigo, 6, 2, premium_screen: true, formats: [ "subtitled", "audio described" ])
    open_films only: "subtitled"

    { "All showings" => "/films", "Premium screens" => "/films?only=premium%2Csubtitled", "Subtitled" => "/films",
      "Audio described" => "/films?only=subtitled%2Caudio_described", "Re-releases" => "/films?only=subtitled%2Cre_release" }.each do |label, href|
      assert_select "nav.filters a[href=?]", href, label
    end
    assert_select "nav.filters a[aria-current=true]", count: 1, text: "Subtitled"
  end

  test "several filters keep the films with a showing that matches them all" do
    show(@alien, 6, 2, premium_screen: true, formats: [ "subtitled" ])
    show(@hamlet, 6, 2, premium_screen: true)
    show(@hamlet, 6, 3, formats: [ "subtitled" ])
    open_films only: "premium,subtitled"

    assert_equal [ "Alien" ], titles
  end

  test "filters that match nothing are named, still removable, and can be cleared" do
    show(@alien, 6, 2)
    open_films only: "premium,subtitled"

    assert_select ".wall-page__empty", /\A\s*Nothing at your cinemas matches Premium screens and Subtitled\.\s+Clear filters\s*\z/
    assert_select ".wall-page__empty a[href='/films']", "Clear filters"
    assert_select "nav.filters a[aria-current=true][href=?]", "/films?only=subtitled", "Premium screens"
    assert_select "nav.filters a[aria-current=true][href=?]", "/films?only=premium", "Subtitled"
    assert_select ".film-wall", count: 0
  end

  def dimmed = css_select("nav.filters a:not([href])").map(&:text)

  test "a filter that would leave nothing with those chosen is dimmed, and can't be followed" do
    show(@alien, 6, 2, premium_screen: true)
    show(@alien, 9, 2, premium_screen: true, formats: [ "subtitled" ])
    show(@hamlet, 6, 2, formats: [ "audio described" ])

    open_films
    assert_equal [ "Re-releases" ], dimmed
    assert_select "nav.filters a.filters__filter[role=link][aria-disabled=true]:not([href]):not([aria-current])", count: 1, text: "Re-releases"
    assert_select "nav.filters a[href]:not([role]):not([aria-disabled])", count: 4

    open_films only: "premium"
    assert_equal [ "Audio described", "Re-releases" ], dimmed
    assert_select "nav.filters a[href=?]", "/films?only=premium%2Csubtitled", "Subtitled"
  end

  test "with chosen filters that match nothing, every other filter is dimmed and those aren't" do
    show(@vertigo, 6, 2, formats: [ "audio described" ])
    open_films only: "premium,subtitled"

    assert_equal [ "Audio described", "Re-releases" ], dimmed
    assert_equal [ "/films", "/films?only=subtitled", "/films?only=premium" ], css_select("nav.filters a[href]").map { |link| link["href"] }
  end

  test "the home page dims no filter, as another day may have some" do
    show(@alien, 6, 1)
    sign_in @user
    get "/", params: { only: "premium" }

    assert_empty dimmed
    assert_select "nav.filters a[href]:not([aria-disabled])", count: 5
  end

  test "says when nothing is showing at all" do
    open_films

    assert_select ".wall-page__empty", /\A\s*Nothing is showing at your cinemas\.\s*\z/
    assert_select ".wall-page__empty a, .film-wall", count: 0
  end

  test "following nothing links to finding cinemas" do
    @user = users(:jo)
    open_films

    assert_select "p", /You aren't following any cinemas yet\./
    assert_select "main a[href='/cinemas']", "Find cinemas"
    assert_select ".film-wall, .wall-page__empty, nav.filters, nav.switch", count: 0
  end

  test "a day, and junk or nested filters, are ignored" do
    show(@alien, 6, 2)
    show(@vertigo, 6, 3)
    sign_in @user
    [ "day=2027-06-03", "day=junk", "day[]=1", "only=junk", "only=,,", "only[]=premium", "only[x]=1", "only=%00" ].each do |query|
      get "/films?#{query}"
      assert_response :success, query
      assert_equal [ "Alien", "Vertigo" ], titles, query
      assert_select "a.film-card__link[href='/films/#{@alien.id}/days']", { count: 1 }, query
    end
  end

  test "a switch under the heading leads between the two pages, keeping the filters but not the day" do
    sign_in @user

    { "/" => "By day", "/films" => "All films" }.each do |page, current|
      get page
      assert_select "h1 + nav.switch[aria-label='Show films']", count: 1
      assert_equal [ [ "By day", "/" ], [ "All films", "/films" ] ], css_select("nav.switch a").map { |link| [ link.text, link["href"] ] }

      get page, params: { day: "2027-06-03", only: "premium,subtitled" }
      assert_equal [ "/?only=premium%2Csubtitled", "/films?only=premium%2Csubtitled" ], css_select("nav.switch a").map { |link| link["href"] }
      assert_select "nav.switch a[aria-current]", count: 1
      assert_select "nav.switch a[aria-current=page]", current
    end
  end

  test "credits TMDB, and leaves the count of unmatched titles to the home page" do
    FilmAlias.create!(raw_title: "Mystery One")
    @user = users(:ada) # an admin
    open_films

    assert_select "footer img[alt=TMDB]", count: 1
    assert_select "[data-unmatched-count]", count: 0
  end

  test "a film's days lead back here, with the filters" do
    show(@alien, 6, 2, formats: [ "subtitled" ])
    sign_in @user

    get "/films/#{@alien.id}/days", params: { day: "2027-06-02", only: "subtitled" }
    assert_select "main > p > a[href=?]", "/films?only=subtitled", "All films"
    assert_select "turbo-frame a", text: "All films", count: 0
  end

  test "more showings take no more queries" do
    show(@vertigo, 6, 2)
    open_films # the visit's refresh
    one = queries { get "/films" }
    @user.follow(@vue)
    10.times { |i| show([ @alien, @hamlet, @vertigo ][i % 3], 6, i + 2, 21, cinema: [ @odeon, @vue ][i % 2]) }

    assert_equal one, queries { get "/films" }
  end
end
