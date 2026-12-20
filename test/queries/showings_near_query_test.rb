require "test_helper"

class ShowingsNearQueryTest < ActiveSupport::TestCase
  # Leicester Square, and cinemas roughly 1, 6 and 20 miles away.
  LAT = 51.5114
  LON = -0.1281

  def query(**options)
    ShowingsNearQuery.new(latitude: LAT, longitude: LON, **options)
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
end
