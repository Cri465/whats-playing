require "test_helper"

class FilmDaysPageTest < ActionDispatch::IntegrationTest
  NOW = Time.zone.local(2027, 6, 1, 12) # British Summer Time, an hour ahead of UTC

  setup do
    travel_to NOW
    # The fixture showing's time depends on when the fixtures were loaded.
    Showing.delete_all
    @user = users(:sam) # follows ODEON Hull
    @odeon = cinemas(:odeon_hull)
    @film = films(:vertigo)
    @release = releases(:vertigo_rerelease)
    @in_wall = { "Turbo-Frame" => "film_#{@film.id}_times" }
  end

  def show(month, day, hour = 19, cinema: @odeon, release: @release, **attrs)
    Showing.create!(release: release, cinema: cinema, starts_at: Time.zone.local(2027, month, day, hour), **attrs)
  end

  def open_days(film = @film, headers: {}, **params)
    sign_in @user
    get "/films/#{film.id}/days", params: params, headers: headers
    assert_response :success
  end

  def row = css_select("nav[aria-label=Days] li").map { |item| item.text.strip }
  def chosen = css_select("nav[aria-label=Days] a[aria-current=true]").map(&:text)
  def heading = css_select("turbo-frame#film_#{@film.id}_day h3").map(&:text)
  def times = css_select("turbo-frame#film_#{@film.id}_day .showtime__time").map(&:text)

  def queries(&)
    found = []
    record = ->(*, payload) { found << payload[:sql] unless payload[:name] == "SCHEMA" }
    ActiveSupport::Notifications.subscribed(record, "sql.active_record", &)
    found.size
  end

  test "signed-out visitors are sent to sign in" do
    get "/films/#{@film.id}/days"
    assert_redirected_to new_user_session_path
  end

  test "lists the days the film is on, with gaps, and the first one's times" do
    show(6, 1)
    show(6, 2, 20)
    show(6, 5)
    show(7, 1)
    show(7, 2)
    show(6, 3, release: films(:alien).releases.create!(kind: "wide", starts_on: Date.new(2027, 6, 3)))
    open_days

    assert_equal [ "Today", "Wed 2", "…", "Sat 5 Jun", "…", "Thu 1 Jul", "Fri 2" ], row
    assert_select "nav li[aria-hidden=true]", count: 2, text: "…"
    assert_equal [ "Today" ], chosen
    assert_equal [ "Today" ], heading
    assert_equal [ "19:00" ], times
  end

  test "the first day gives its month when it isn't today" do
    show(6, 3)
    show(6, 4)
    open_days

    assert_equal [ "Thu 3 Jun", "Fri 4" ], row
    assert_equal [ "Thu 3 Jun" ], chosen
    assert_equal [ "Thursday 3 June" ], heading
  end

  test "each day links to this page for it, swapping only the times" do
    show(6, 1, premium_screen: true, formats: [ "subtitled" ])
    show(6, 2, premium_screen: true, formats: [ "subtitled" ])
    open_days only: "premium,subtitled"

    assert_equal [ "2027-06-01", "2027-06-02" ].map { |day| "/films/#{@film.id}/days?day=#{day}&only=premium%2Csubtitled" },
                 css_select("nav[aria-label=Days] a").map { |link| link["href"] }
    assert_select "nav[aria-label=Days] a[data-turbo-frame=film_#{@film.id}_day][data-turbo-prefetch=false]", count: 2
    assert_select "turbo-frame#film_#{@film.id}_times nav[aria-label=Days]", count: 1
    assert_select "turbo-frame#film_#{@film.id}_times turbo-frame#film_#{@film.id}_day[target=_top]:not([src])", count: 1
    assert_select "turbo-frame#film_#{@film.id}_day nav", count: 0
  end

  # Turbo's own way of changing the address, data-turbo-action, stops it managing
  # scrolling on every page after.
  test "says whether it's the film's own page, where the address follows the day, or the wall" do
    show(6, 1)
    show(6, 2)

    { {} => "true", @in_wall => "false" }.each do |headers, own_page|
      open_days headers: headers
      assert_select "[data-controller=film-days][data-film-days-own-page-value=#{own_page}]", count: 1
      assert_select "[data-turbo-action]", count: 0
    end
  end

  test "a click on a day is watched, and so are its reply, a refusal, a failure and the panel closing" do
    show(6, 1)
    show(6, 2)

    [ {}, @in_wall ].each do |headers|
      open_days headers: headers
      assert_select "[data-controller=film-days]", count: 1 do |elements|
        assert_equal %w[turbo:before-fetch-response->film-days#replied turbo:fetch-request-error->film-days#errored
                        turbo:frame-missing->film-days#missing turbo:frame-render->film-days#arrived
                        film-wall:shut@document->film-days#abandon], elements.first["data-action"].split
        assert_select "nav a[data-film-days-target=link][data-action='film-days#choose']", count: 2
        assert_select "turbo-frame#film_#{@film.id}_day[data-film-days-target=frame]", count: 1
      end
    end
  end

  test "a swap is announced outside the frame, and only by the day's heading or that there's nothing left" do
    show(6, 1, 13)
    show(6, 2)
    open_days

    assert_select "[aria-live]", count: 1
    assert_select "[data-controller=film-days] > p.visually-hidden[aria-live=polite][data-film-days-target=announcement]", count: 1, text: ""
    assert_select "turbo-frame#film_#{@film.id}_day [data-film-days-target=heading]", count: 1, text: "Today"

    Showing.delete_all
    open_days
    assert_select "turbo-frame#film_#{@film.id}_day [data-film-days-target=heading]", count: 1, text: "No more showings."
  end

  test "the times say which day they are, to be marked in the row" do
    show(6, 1)
    show(6, 3)
    open_days
    assert_equal [ "2027-06-01", "2027-06-03" ], css_select("nav[aria-label=Days] a").map { |link| link["data-day"] }

    # Asked for a day that has run out.
    open_days headers: { "Turbo-Frame" => "film_#{@film.id}_day" }, day: "2027-06-02"
    assert_select "turbo-frame#film_#{@film.id}_day > [data-film-days-target=day][data-day='2027-06-01']", count: 1
  end

  test "holds one message for a day that can't be loaded, not shown until needed" do
    show(6, 1)
    show(6, 2)
    open_days

    assert_select "[data-controller=film-days] > template[data-film-days-target=problem]", count: 1 do
      assert_select "p[role=alert]", /\ACouldn't load that day\.\s+Try again\.\z/
      assert_select "button[type=button][data-action='film-days#retry']", "Try again"
    end
    assert_select "[aria-busy]", count: 0
  end

  test "gives the day asked for" do
    show(6, 1)
    show(6, 2, 20)
    open_days day: "2027-06-02"

    assert_equal [ "Wed 2" ], chosen
    assert_equal [ "Wednesday 2 June" ], heading
    assert_equal [ "20:00" ], times
  end

  test "a day the film isn't on, or no longer is, gives its first day" do
    show(6, 1, 13)
    show(6, 3, 20)

    open_days day: "2027-06-02"
    assert_equal [ [ "Today" ], [ "Today" ], [ "13:00" ] ], [ chosen, heading, times ]

    travel_to Time.zone.local(2027, 6, 1, 13)
    open_days day: "2027-06-01"
    assert_equal [ [ "Thursday 3 June" ], [ "20:00" ] ], [ heading, times ]
  end

  test "a film on for one day has no row" do
    show(6, 2, 18)
    show(6, 2, 20)
    open_days

    assert_select "nav[aria-label=Days]", count: 0
    assert_equal [ "Wednesday 2 June" ], heading
    assert_equal [ "18:00", "20:00" ], times
  end

  test "a day begins at midnight in London" do
    show(6, 2, 23)
    show(6, 3, 0)
    open_days

    assert_equal [ "Wed 2 Jun", "Thu 3" ], row
    assert_equal [ "23:00" ], times
  end

  test "days more than a year ahead aren't listed" do
    show(6, 2)
    Showing.create!(release: @release, cinema: @odeon, starts_at: Time.zone.local(2028, 5, 31, 19))
    Showing.create!(release: @release, cinema: @odeon, starts_at: Time.zone.local(2028, 6, 1, 19))
    open_days

    assert_equal [ "Wed 2 Jun", "…", "Wed 31 May" ], row
  end

  test "filters apply to the days and the times, and are named after the day" do
    show(6, 1)
    show(6, 2, 18)
    show(6, 2, 20, formats: [ "subtitled" ])
    show(6, 3, 21, premium_screen: true, formats: [ "subtitled" ])

    open_days only: "subtitled"
    assert_equal [ "Wed 2 Jun", "Thu 3" ], row
    assert_equal [ "Wednesday 2 June, subtitled only" ], heading
    assert_equal [ "20:00" ], times

    open_days only: "premium,subtitled"
    assert_empty row
    assert_equal [ "Thursday 3 June, premium screens and subtitled only" ], heading
    assert_equal [ "21:00" ], times
  end

  test "shows the title, certificate and length, and the chosen day's kinds with its times" do
    @film.update!(certificate: "12A", runtime_minutes: 128)
    show(6, 1)
    show(6, 2, release: @film.releases.create!(kind: "preview", starts_on: Date.new(2027, 6, 2)))
    show(6, 3, release: @film.releases.create!(kind: "wide", starts_on: Date.new(2027, 6, 3)))

    { "2027-06-01" => [ "Re-release" ], "2027-06-02" => [ "Preview" ], "2027-06-03" => [] }.each do |day, kinds|
      open_days day: day
      assert_select "h1", "Vertigo"
      assert_select "title", "Vertigo"
      assert_select ".film-times__certificate", "12A"
      assert_select ".film-times__length", "128 mins"
      assert_equal kinds, css_select(".film-times__kind").map(&:text)
      assert_equal kinds, css_select("turbo-frame#film_#{@film.id}_day .film-times__kind").map(&:text)
    end
  end

  test "headings run in order as a page, and as a frame sit below the wall's" do
    show(6, 1)
    levels = -> { css_select("h1, h2, h3, h4").map { |heading| [ heading.name, heading.text.strip ] } }
    below = [ [ "h3", "Today" ], [ "h4", "ODEON Hull" ] ]

    open_days
    assert_equal [ [ "h1", "Vertigo" ], *below ], levels.call
    open_days headers: @in_wall
    assert_equal [ [ "h2", "Vertigo" ], *below ], levels.call
    open_days headers: { "Turbo-Frame" => "film_#{@film.id}_day" }
    assert_equal below, css_select("turbo-frame#film_#{@film.id}_day").css("h1, h2, h3, h4").map { |heading| [ heading.name, heading.text.strip ] }
  end

  test "gives only the cinemas you follow" do
    show(6, 2)
    show(6, 1, cinema: cinemas(:vue_hull))
    show(6, 2, 20, cinema: cinemas(:vue_hull))
    open_days

    assert_equal [ "Wednesday 2 June" ], heading
    assert_equal [ "19:00" ], times
    assert_no_match "Vue Hull", response.body
  end

  test "text from chains and TMDB is escaped" do
    @film.update!(title: "<script>x()</script>", certificate: "<b>18</b>")
    @odeon.update!(name: "<img src=x>")
    show(6, 1, formats: [ "<i>35mm</i>" ], booking_url: "javascript:alert(1)")
    open_days

    assert_select "h1", "<script>x()</script>"
    assert_select "h4", "<img src=x>"
    assert_select "main script, main img, main i, main b, a.showtime__time", count: 0
  end

  test "junk, nested and impossible parameters mean the first day and every showing" do
    show(6, 2)
    show(6, 3)
    sign_in @user
    [ "day=junk", "day=2027-02-30", "day=2027-05-31", "day=2028-06-02", "day=20270603", "day[]=2027-06-03", "day[x]=1", "day=%00",
      "day=#{'2' * 500}", "only=junk", "only[]=premium", "only[x]=1" ].each do |query|
      get "/films/#{@film.id}/days?#{query}"
      assert_response :success, query
      assert_equal [ [ "Wed 2 Jun" ], [ "19:00" ] ], [ chosen, times ], query
    end
  end

  test "a film with nothing left, or none that match, says so inside both frames" do
    { 11 => nil, 19 => "subtitled" }.each do |hour, only|
      show(6, 1, hour)
      open_days only: only
      assert_select "turbo-frame#film_#{@film.id}_times turbo-frame#film_#{@film.id}_day .film-times__empty", "No more showings."
      assert_select "h1", "Vertigo"
      assert_select "h3, nav[aria-label=Days], .showtime", count: 0
    end
  end

  test "a film that doesn't exist says the same inside both frames" do
    show(6, 1)
    sign_in @user
    [ "0", "999999999", "99999999999999999999", "junk" ].each do |id|
      get "/films/#{id}/days"
      assert_response :success, id
      assert_select "turbo-frame#film_#{id.to_i}_times turbo-frame#film_#{id.to_i}_day .film-times__empty", { text: "No more showings." }, id
      assert_select "nav[aria-label=Days], .showtime", { count: 0 }, id
    end
  end

  test "more showings take no more queries" do
    show(6, 1)
    open_days # the visit's refresh
    one = queries { get "/films/#{@film.id}/days" }
    vue = cinemas(:vue_hull)
    @user.follow(vue)
    show(6, 1, cinema: vue)
    10.times { |i| show(6, i + 1, 21) }

    assert_equal one, queries { get "/films/#{@film.id}/days" }
  end

  test "a reply for a frame leaves the session cookie alone, so a late one can't undo signing out" do
    sign_in @user
    get root_path
    assert cookies["_whats_playing_session"].present?

    [ "times", "day" ].each do |frame|
      get days_film_path(@film), headers: { "Turbo-Frame" => "film_#{@film.id}_#{frame}" }
      assert_response :success
      assert_nil response.headers["Set-Cookie"], frame
    end
  end
end
