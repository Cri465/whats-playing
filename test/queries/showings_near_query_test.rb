require "test_helper"

class ShowingsNearQueryTest < ActiveSupport::TestCase
  # Leicester Square, and cinemas roughly 1, 6 and 20 miles away.
  LAT = 51.5114
  LON = -0.1281

  def query(**options)
    ShowingsNearQuery.new(latitude: LAT, longitude: LON, **options)
  end

  def release_of(kind)
    create_release(kind: kind, film: create_film(title: "#{kind} film"))
  end

  def cinema_at(latitude, longitude, **attrs)
    create_cinema(latitude: latitude, longitude: longitude, **attrs)
  end

  test "includes a cinema inside the radius and excludes one outside" do
    near = create_showing(cinema: cinema_at(51.5200, -0.1000))
    far = create_showing(cinema: cinema_at(51.7500, -0.3400))

    results = query(radius: 5).results.to_a

    assert_includes results, near
    assert_not_includes results, far
  end

  test "a wider radius reaches further" do
    far = create_showing(cinema: cinema_at(51.7500, -0.3400))

    assert_not_includes query(radius: 5).results.to_a, far
    assert_includes query(radius: 50).results.to_a, far
  end

  test "exposes the distance, within 0.05 miles of the Ruby calculation" do
    cinema = cinema_at(51.5200, -0.1000)
    showing = create_showing(cinema: cinema)

    expected = Geo::Haversine.distance_miles(LAT, LON, cinema.latitude.to_f, cinema.longitude.to_f)

    assert_in_delta expected, query(radius: 5).results.find(showing.id).distance_miles, 0.05
  end

  test "excludes cinemas missing a coordinate" do
    create_showing(cinema: cinema_at(nil, -0.1000))
    create_showing(cinema: cinema_at(51.5200, nil))

    assert_empty query(radius: 500).results.to_a
  end

  test "excludes withdrawn showings" do
    cinema = cinema_at(51.5200, -0.1000)
    live = create_showing(cinema: cinema)
    create_showing(cinema: cinema, withdrawn_at: Time.current)

    assert_equal [ live ], query(radius: 5).results.to_a
  end

  test "orders by start time, then distance" do
    nearer = cinema_at(51.5120, -0.1280)
    farther = cinema_at(51.5200, -0.1000)
    start = 2.days.from_now.change(usec: 0)
    later = create_showing(cinema: nearer, starts_at: start + 1.hour)
    far_first = create_showing(cinema: farther, starts_at: start)
    near_first = create_showing(cinema: nearer, starts_at: start)

    assert_equal [ near_first, far_first, later ], query(radius: 5).results.to_a
  end

  test "reading film and cinema from many results adds no queries per row" do
    3.times { create_showing(cinema: cinema_at(51.5200, -0.1000)) }
    results = query(radius: 5).results

    queries = []
    callback = ->(*, payload) { queries << payload[:sql] unless payload[:name] == "SCHEMA" }
    ActiveSupport::Notifications.subscribed(callback, "sql.active_record") do
      results.each { |showing| [ showing.cinema.name, showing.release.film.title ] }
    end

    assert_operator queries.size, :<=, 4, queries.join("\n")
  end

  test "counting agrees with loading" do
    3.times { create_showing(cinema: cinema_at(51.5200, -0.1000)) }
    results = query(radius: 5).results

    assert_equal 3, results.to_a.size
    assert_equal 3, results.count
  end

  test "days includes the first day, through 23:59 on the last" do
    cinema = cinema_at(51.5200, -0.1000)
    from = Date.new(2026, 7, 1)
    before = create_showing(cinema: cinema, starts_at: Time.zone.local(2026, 6, 30, 23, 59))
    first = create_showing(cinema: cinema, starts_at: Time.zone.local(2026, 7, 1, 0, 0))
    last = create_showing(cinema: cinema, starts_at: Time.zone.local(2026, 7, 3, 23, 59))
    after = create_showing(cinema: cinema, starts_at: Time.zone.local(2026, 7, 4, 0, 0))

    results = query(radius: 5, from: from, days: 3).results.to_a

    assert_equal [ first, last ], results
    assert_not_includes results, before
    assert_not_includes results, after
  end

  test "kinds: nil gives all, one or several filter" do
    cinema = cinema_at(51.5200, -0.1000)
    wide = create_showing(cinema: cinema, release: release_of("wide"))
    re_release = create_showing(cinema: cinema, release: release_of("re_release"))
    preview = create_showing(cinema: cinema, release: release_of("preview"))

    assert_equal [ wide, re_release, preview ].to_set, query(radius: 5).results.to_set
    assert_equal [ re_release ], query(radius: 5, kinds: [ "re_release" ]).results.to_a
    assert_equal [ wide, preview ].to_set, query(radius: 5, kinds: %w[wide preview]).results.to_set
  end

  test "an unknown kind is ignored" do
    cinema = cinema_at(51.5200, -0.1000)
    wide = create_showing(cinema: cinema, release: release_of("wide"))
    create_showing(cinema: cinema, release: release_of("preview"))

    search = query(radius: 5, kinds: %w[wide nonsense])

    assert_equal [ "wide" ], search.kinds
    assert_equal [ wide ], search.results.to_a
  end

  JUNK = [ "abc", nil, "", "1e999", "NaN", { "a" => 1 } ].freeze

  test "junk radius gives the default of 10" do
    JUNK.each { |junk| assert_equal 10, query(radius: junk).radius, junk.inspect }
  end

  test "junk days gives the default of 7" do
    JUNK.each { |junk| assert_equal 7, query(days: junk).days, junk.inspect }
  end

  test "radius is kept to 1 through 500 and truncated to a whole number" do
    assert_equal 1, query(radius: "-5").radius
    assert_equal 1, query(radius: "0").radius
    assert_equal 500, query(radius: "99999").radius
    assert_equal 5, query(radius: "5.7").radius
  end

  test "days is kept to 1 through 90 and truncated to a whole number" do
    assert_equal 1, query(days: "-5").days
    assert_equal 1, query(days: "0").days
    assert_equal 90, query(days: "99999").days
    assert_equal 5, query(days: "5.7").days
  end

  test "excludes inactive cinemas and cinemas on inactive chains" do
    visible = create_showing(cinema: cinema_at(51.5200, -0.1000))
    create_showing(cinema: cinema_at(51.5200, -0.1000, active: false))
    create_showing(cinema: cinema_at(51.5200, -0.1000, chain: create_chain(active: false)))

    assert_equal [ visible ], query(radius: 5).results.to_a
  end

  test "excludes cinemas the user has muted, but not another user's mutes" do
    user = create_user
    other = create_user
    muted = cinema_at(51.5200, -0.1000)
    kept = cinema_at(51.5200, -0.1000)
    other_muted = cinema_at(51.5200, -0.1000)
    UserCinema.create!(user: user, cinema: muted, muted: true)
    UserCinema.create!(user: user, cinema: kept, favourite: true)
    UserCinema.create!(user: other, cinema: other_muted, muted: true)
    create_showing(cinema: muted)
    kept_showing = create_showing(cinema: kept)
    other_muted_showing = create_showing(cinema: other_muted)

    assert_equal [ kept_showing, other_muted_showing ].to_set, query(radius: 5, user: user).results.to_set
  end

  test "by_day groups by London date, in order" do
    cinema = cinema_at(51.5200, -0.1000)
    from = Date.new(2026, 7, 1)
    late_utc = create_showing(cinema: cinema, starts_at: Time.utc(2026, 7, 1, 22, 30))
    next_day = create_showing(cinema: cinema, starts_at: Time.utc(2026, 7, 1, 23, 30))
    earlier = create_showing(cinema: cinema, starts_at: Time.utc(2026, 7, 1, 9, 0))

    by_day = query(radius: 5, from: from, days: 3).by_day

    assert_equal [ Date.new(2026, 7, 1), Date.new(2026, 7, 2) ], by_day.keys
    assert_equal [ earlier, late_utc ], by_day[Date.new(2026, 7, 1)]
    assert_equal [ next_day ], by_day[Date.new(2026, 7, 2)]
  end

  test "premium: true gives only premium screens" do
    cinema = cinema_at(51.5200, -0.1000)
    ordinary = create_showing(cinema: cinema)
    premium = create_showing(cinema: cinema, premium_screen: true)

    assert_equal [ premium ], query(premium: true).results.to_a
    assert_equal [ ordinary, premium ].to_set, query.results.to_set
  end

  test "film: gives only that film, and combines with kinds and premium" do
    cinema = cinema_at(51.5200, -0.1000)
    film = create_film(title: "Dune")
    wide = create_showing(cinema: cinema, release: create_release(film: film, kind: "wide"), premium_screen: true)
    preview = create_showing(cinema: cinema, release: create_release(film: film, kind: "preview"))
    create_showing(cinema: cinema, release: release_of("wide"), premium_screen: true)

    assert_equal [ wide, preview ].to_set, query(film: film).results.to_set
    assert_equal [ wide ], query(film: film, premium: true, kinds: "wide").results.to_a
  end
end
