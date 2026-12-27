require "test_helper"

class FilmTimesPageTest < ActionDispatch::IntegrationTest
  NOW = Time.zone.local(2027, 6, 1, 12) # British Summer Time, an hour ahead of UTC

  setup do
    travel_to NOW
    # The fixture showing's time depends on when the fixtures were loaded.
    Showing.delete_all
    @user = users(:sam) # follows ODEON Hull
    @odeon = cinemas(:odeon_hull)
    @film = films(:vertigo)
    @release = releases(:vertigo_rerelease)
  end

  def show(at: Time.zone.local(2027, 6, 1, 19, 30), cinema: @odeon, release: @release, **attrs)
    Showing.create!(release: release, cinema: cinema, starts_at: at, **attrs)
  end

  def open_times(film = @film, headers: {}, **params)
    sign_in @user
    get "/films/#{film.id}", params: params, headers: headers
    assert_response :success
  end

  def queries(&)
    found = []
    record = ->(*, payload) { found << payload[:sql] unless payload[:name] == "SCHEMA" }
    ActiveSupport::Notifications.subscribed(record, "sql.active_record", &)
    found.size
  end

  test "signed-out visitors are sent to sign in" do
    get "/films/#{@film.id}"
    assert_redirected_to new_user_session_path
  end

  test "shows the title, certificate, length and kind" do
    @film.update!(certificate: "12A", runtime_minutes: 128)
    show
    open_times

    assert_select "turbo-frame#film_#{@film.id}_times" do
      assert_select "h1", "Vertigo"
      assert_select ".film-times__certificate", "12A"
      assert_select ".film-times__length", "128 mins"
      assert_select ".film-times__kind", "Re-release"
    end
  end

  test "limited, preview and special kinds are named too, each once" do
    %w[limited preview special preview].each do |kind|
      show(release: @film.releases.create!(kind: kind, starts_on: Date.new(2027, 6, 1)), screen_name: SecureRandom.hex(4))
    end
    open_times

    assert_equal %w[Limited Preview Special], css_select(".film-times__kind").map(&:text).sort
  end

  test "says which day the times are for, as a page and inside the frame" do
    [ {}, { "Turbo-Frame" => "film_#{@film.id}_times" } ].each do |headers|
      open_times headers: headers
      assert_select "turbo-frame .film-times__day", "Times for today"

      open_times headers: headers, day: "2027-06-02"
      assert_select "turbo-frame .film-times__day", "Times for Wednesday 2 June"
    end
  end

  test "names the filters in use, as a page and inside the frame" do
    { "premium" => "premium screens only", "subtitled" => "subtitled only", "audio_described" => "audio described only",
      "re_release" => "re-releases only", "premium,subtitled" => "premium screens and subtitled only",
      "premium,subtitled,audio_described" => "premium screens, subtitled and audio described only" }.each do |only, words|
      [ {}, { "Turbo-Frame" => "film_#{@film.id}_times" } ].each do |headers|
        open_times headers: headers, only: only
        assert_select "turbo-frame .film-times__day", "Times for today, #{words}"

        open_times headers: headers, day: "2027-06-02", only: only
        assert_select "turbo-frame .film-times__day", "Times for Wednesday 2 June, #{words}"
      end
    end
  end

  test "leaves out what isn't known" do
    @release.update!(kind: "wide")
    show
    open_times

    assert_select ".film-times__certificate, .film-times__length, .film-times__kind", count: 0
  end

  test "lists each cinema by name with its London times in order" do
    vue = cinemas(:vue_hull)
    @user.follow(vue)
    show(cinema: vue, at: Time.zone.local(2027, 6, 1, 14))
    show(at: Time.utc(2027, 6, 1, 20, 15))
    show(at: Time.zone.local(2027, 6, 1, 13, 5))
    open_times

    assert_select "section.film-times__cinema", count: 2
    assert_select "section.film-times__cinema h2" do |names|
      assert_equal [ "ODEON Hull", "Vue Hull" ], names.map { |name| name.text.strip }
    end
    assert_select "section.film-times__cinema:first-of-type .showtime__time" do |times|
      assert_equal [ "13:05", "21:15" ], times.map(&:text)
    end
  end

  test "each time carries its labels" do
    show(formats: [ "iSense", "subtitled", "audio described" ])
    show(at: Time.zone.local(2027, 6, 1, 21))
    open_times

    assert_select ".showtime:first-of-type .label", count: 3
    assert_select ".showtime:first-of-type .label", text: "Subtitled"
    assert_select ".showtime:first-of-type .label .visually-hidden", text: "Audio described"
    assert_select ".showtime .label--quiet", count: 1, text: /AD/
    assert_select ".showtime:last-of-type .label", count: 0
  end

  test "a time links to booking, and a cinema's name to its own site, leaving the frame" do
    @odeon.update!(listings_url: "https://cinema.example.com/hull")
    show(booking_url: "https://tickets.example.com/1")
    open_times

    assert_select "a.showtime__time[href='https://tickets.example.com/1'][rel='noopener noreferrer'][data-turbo-frame=_top]", "19:30"
    assert_select "h2 a[href='https://cinema.example.com/hull'][rel='noopener noreferrer'][data-turbo-frame=_top]", "ODEON Hull"
  end

  test "a time's link names the film, cinema, time and labels for screen readers" do
    @film.update!(title: %q(<b>"Tom" & Jerry's</b>))
    @odeon.update!(name: %q(O'Neill's "Plaza" & <i>Bar</i>))
    show(booking_url: "https://tickets.example.com/1", formats: [ "audio described", "subtitled", %q(Q&A "live" <u>) ])
    show(at: Time.zone.local(2027, 6, 1, 21), booking_url: "https://tickets.example.com/2")
    open_times

    names = css_select("a.showtime__time").map { |link| link["aria-label"] }
    start = %q(Book <b>"Tom" & Jerry's</b> at O'Neill's "Plaza" & <i>Bar</i>)
    assert_equal [ %(#{start}, 19:30, Audio described, Subtitled, Q&A "live" <u>), "#{start}, 21:00" ], names
    assert_select "main b, main i, main u", count: 0
    # The link has said them.
    assert_select ".showtime .labels[aria-hidden=true]", count: 1
  end

  test "a time without a link isn't called a booking, and its labels are still read" do
    show(formats: [ "subtitled" ])
    open_times

    assert_select "span.showtime__time:not([aria-label])", "19:30"
    assert_select ".showtime .labels:not([aria-hidden]) .label", "Subtitled"
  end

  test "http booking URLs are linked too" do
    show(booking_url: "http://tickets.example.com/2")
    open_times

    assert_select "a.showtime__time[href='http://tickets.example.com/2']", "19:30"
  end

  test "unsafe, malformed or missing booking and cinema URLs get no link" do
    @odeon.update!(listings_url: "javascript:alert(1)")
    show(at: Time.zone.local(2027, 6, 1, 18), booking_url: "javascript:alert(1)")
    show(at: Time.zone.local(2027, 6, 1, 19), booking_url: "http://bad host/ x")
    show(at: Time.zone.local(2027, 6, 1, 20), booking_url: nil)
    open_times

    assert_select "span.showtime__time", count: 3
    assert_select "a.showtime__time, h2 a", count: 0
    assert_select "h2", "ODEON Hull"
    assert_no_match(/javascript:/, response.body)
  end

  test "text from chains and TMDB is escaped" do
    @film.update!(title: "<script>x()</script>", certificate: "<b>18</b>")
    @odeon.update!(name: "<img src=x>")
    show(formats: [ "<i>35mm</i>" ])
    open_times

    assert_select "h1", "<script>x()</script>"
    assert_select "h2", "<img src=x>"
    assert_select ".label", "<i>35mm</i>"
    assert_select "main script, main img, main i, main b", count: 0
  end

  test "gives only the cinemas you follow" do
    show(cinema: cinemas(:vue_hull))
    open_times

    assert_select "section.film-times__cinema", count: 0
    assert_select ".film-times__empty", "No more showings that day."
    assert_no_match "Vue Hull", response.body
  end

  test "keeps to the day and filter, and the link back keeps them too" do
    show(at: Time.zone.local(2027, 6, 1, 19))
    show(at: Time.zone.local(2027, 6, 2, 17))
    show(at: Time.zone.local(2027, 6, 2, 20), formats: [ "subtitled" ])

    open_times
    assert_select ".showtime__time" do |times|
      assert_equal [ "19:00" ], times.map(&:text)
    end

    open_times day: "2027-06-02", only: "subtitled"
    assert_select ".showtime__time" do |times|
      assert_equal [ "20:00" ], times.map(&:text)
    end
    assert_select "a.film-times-page__back[href='/?day=2027-06-02&only=subtitled']", text: "By day"
  end

  test "several filters keep only the times that match them all, and the link back keeps them" do
    show(at: Time.zone.local(2027, 6, 1, 18), premium_screen: true)
    show(at: Time.zone.local(2027, 6, 1, 19), formats: [ "subtitled" ])
    show(at: Time.zone.local(2027, 6, 1, 20), premium_screen: true, formats: [ "subtitled" ])
    open_times only: "premium,subtitled"

    assert_equal [ "20:00" ], css_select(".showtime__time").map(&:text)
    assert_select "a.film-times-page__back[href=?]", "/?day=2027-06-01&only=premium%2Csubtitled"
  end

  test "a showing just after midnight belongs to the next day" do
    show(at: Time.utc(2027, 6, 1, 23, 30))

    open_times
    assert_select ".film-times__empty"
    open_times day: "2027-06-02"
    assert_select ".showtime__time", "00:30"
  end

  test "junk, nested and impossible parameters mean today and every showing" do
    show
    sign_in @user
    [ "day=junk", "day=2027-02-30", "day=2027-13-01", "day=2027-05-31", "day=2028-06-01", "day=99999999-01-01", "day=20270602",
      "day[]=2027-06-02", "day[x]=1", "day=%00", "day=#{'2' * 500}", "only=junk", "only[]=premium", "only[x]=1" ].each do |query|
      get "/films/#{@film.id}?#{query}"
      assert_response :success, query
      assert_select ".showtime__time", { text: "19:30" }, query
    end
  end

  test "a film with no showings left says so" do
    show(at: NOW - 1.minute)
    open_times

    assert_select "turbo-frame#film_#{@film.id}_times .film-times__empty", "No more showings that day."
    assert_select "h1", "Vertigo"
  end

  test "a film that doesn't exist says the same inside its frame" do
    sign_in @user
    [ "0", "999999999", "99999999999999999999", "junk" ].each do |id|
      get "/films/#{id}"
      assert_response :success, id
      assert_select "turbo-frame#film_#{id.to_i}_times .film-times__empty", { text: "No more showings that day." }, id
    end
  end

  test "as a frame the title sits below the wall's heading" do
    show
    open_times headers: { "Turbo-Frame" => "film_#{@film.id}_times" }

    assert_select "turbo-frame#film_#{@film.id}_times h2", "Vertigo"
    assert_select "h1", count: 0
    assert_select ".film-times__cinema h3", "ODEON Hull"
  end

  test "more showings take no more queries" do
    show
    open_times # the visit's refresh
    one = queries { get "/films/#{@film.id}" }
    vue = cinemas(:vue_hull)
    @user.follow(vue)
    show(cinema: vue)
    show(at: Time.zone.local(2027, 6, 1, 21))

    assert_equal one, queries { get "/films/#{@film.id}" }
  end

  test "a times reply for the wall leaves the session cookie alone, so a late one can't undo signing out" do
    sign_in @user
    get root_path
    assert cookies["_whats_playing_session"].present?

    get film_path(@film), headers: { "Turbo-Frame" => "film_#{@film.id}_times" }
    assert_response :success
    assert_nil response.headers["Set-Cookie"]
  end
end
