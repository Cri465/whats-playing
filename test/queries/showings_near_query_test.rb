require "test_helper"

class ShowingsNearQueryTest < ActiveSupport::TestCase
  RITZY = [ 51.4613, -0.1156 ].freeze       # origin for every test
  CURZON_SOHO = [ 51.5129, -0.1316 ].freeze # ~3.6 miles away
  HACKNEY = [ 51.5470, -0.0552 ].freeze     # ~6.1 miles away
  BRIGHTON = [ 50.8225, -0.1372 ].freeze    # ~44 miles away

  setup do
    @chain = create_chain
    @near = create_cinema(chain: @chain, name: "Curzon Soho", site_slug: "soho",
                          latitude: CURZON_SOHO[0], longitude: CURZON_SOHO[1])
    @mid = create_cinema(chain: @chain, name: "Hackney", site_slug: "hackney",
                         latitude: HACKNEY[0], longitude: HACKNEY[1])
    @far = create_cinema(chain: @chain, name: "Brighton", site_slug: "brighton",
                         latitude: BRIGHTON[0], longitude: BRIGHTON[1])
    @today = Date.new(2026, 10, 3)
  end

  def query(**overrides)
    ShowingsNearQuery.new(**{ latitude: RITZY[0], longitude: RITZY[1],
                              radius_miles: 5, from: @today, days: 7 }.merge(overrides))
  end

  def showing_at(cinema, days_from_today: 0, hour: 19, kind: "wide", film: nil)
    film ||= create_film(title: "Film #{SecureRandom.hex(3)}", year: 2026)
    release = create_release(film: film, kind: kind,
                             starts_on: @today, ends_on: @today + 30)
    create_showing(release: release, cinema: cinema,
                   starts_at: Time.zone.local(2026, 10, 3 + days_from_today, hour, 0))
  end

  # --- radius ---

  test "includes a cinema inside the radius" do
    showing = showing_at(@near)

    assert_equal [ showing ], query.results.to_a
  end

  test "excludes a cinema outside the radius" do
    showing_at(@mid)

    assert_empty query(radius_miles: 5).results.to_a
  end

  test "a wider radius reaches further" do
    showing = showing_at(@mid)

    assert_includes query(radius_miles: 10).results, showing
  end

  test "excludes a cinema far outside the radius" do
    showing_at(@far)

    assert_empty query(radius_miles: 25).results.to_a
  end

  test "exposes the distance on each row" do
    showing_at(@near)

    assert_in_delta 3.65, query.results.first.distance_miles, 0.15
  end

  test "excludes cinemas with no coordinates rather than raising" do
    unplaced = create_cinema(chain: @chain, name: "Unplaced", site_slug: "unplaced",
                             latitude: nil, longitude: nil)
    showing_at(unplaced)

    assert_empty query(radius_miles: 500).results.to_a
  end

  test "clamps an absurd radius" do
    assert_equal ShowingsNearQuery::MAX_RADIUS_MILES, query(radius_miles: 99_999).radius_miles
  end

  test "treats a non-positive radius as the minimum" do
    assert_equal 1, query(radius_miles: 0).radius_miles
    assert_equal 1, query(radius_miles: -5).radius_miles
  end

  test "falls back to the default radius for a non-numeric value" do
    # These arrive as query-string parameters, so a junk value is a matter of
    # when, not if. Falling back beats raising on a URL someone mistyped.
    assert_equal 10, query(radius_miles: "abc").radius_miles
    assert_equal 10, query(radius_miles: nil).radius_miles
    assert_equal 10, query(radius_miles: "").radius_miles
  end

  # --- dates ---

  test "includes showings inside the window" do
    showing = showing_at(@near, days_from_today: 6)

    assert_includes query(days: 7).results, showing
  end

  test "excludes showings after the window" do
    showing_at(@near, days_from_today: 8)

    assert_empty query(days: 7).results.to_a
  end

  test "excludes showings before the window" do
    showing_at(@near, days_from_today: -1)

    assert_empty query.results.to_a
  end

  test "includes a showing late on the final day" do
    showing = showing_at(@near, days_from_today: 6, hour: 23)

    assert_includes query(days: 7).results, showing
  end

  test "clamps an absurd day count" do
    assert_equal ShowingsNearQuery::MAX_DAYS, query(days: 99_999).days
  end

  test "treats a non-positive day count as one day" do
    assert_equal 1, query(days: 0).days
    assert_equal 1, query(days: -3).days
  end

  test "falls back to the default day count for a non-numeric value" do
    assert_equal 7, query(days: "soon").days
    assert_equal 7, query(days: nil).days
    assert_equal 7, query(days: "").days
  end

  # --- kind filter ---

  test "returns every kind by default" do
    wide = showing_at(@near, kind: "wide")
    rerelease = showing_at(@near, kind: "re_release", hour: 20)

    assert_equal 2, query.results.count
    assert_includes query.results, wide
    assert_includes query.results, rerelease
  end

  test "isolates a single kind" do
    showing_at(@near, kind: "wide")
    rerelease = showing_at(@near, kind: "re_release", hour: 20)

    assert_equal [ rerelease ], query(kind: "re_release").results.to_a
  end

  test "accepts several kinds" do
    showing_at(@near, kind: "wide")
    rerelease = showing_at(@near, kind: "re_release", hour: 20)
    special = showing_at(@near, kind: "special", hour: 21)

    assert_equal [ rerelease, special ].map(&:id).sort,
                 query(kind: %w[re_release special]).results.map(&:id).sort
  end

  test "ignores an unknown kind rather than filtering everything out" do
    showing = showing_at(@near, kind: "wide")

    assert_includes query(kind: "nonsense").results, showing
  end

  # --- withdrawal and ordering ---

  test "excludes withdrawn showings" do
    showing_at(@near).update!(withdrawn_at: Time.current)

    assert_empty query.results.to_a
  end

  test "orders by start time" do
    later = showing_at(@near, days_from_today: 3)
    earlier = showing_at(@near, days_from_today: 1)

    assert_equal [ earlier, later ], query.results.to_a
  end

  test "breaks ties by distance" do
    further = showing_at(@mid, days_from_today: 1)
    nearer = showing_at(@near, days_from_today: 1)

    assert_equal [ nearer, further ], query(radius_miles: 10).results.to_a
  end

  test "grouped_by_day buckets results by local date in order" do
    day_three = showing_at(@near, days_from_today: 2)
    day_one = showing_at(@near, days_from_today: 0)

    grouped = query.grouped_by_day

    assert_equal [ @today, @today + 2 ], grouped.keys
    assert_equal [ day_one ], grouped[@today]
    assert_equal [ day_three ], grouped[@today + 2]
  end

  test "avoids an N+1 when reading film and cinema from results" do
    3.times { |i| showing_at(@near, days_from_today: i) }

    results = query.results.to_a

    assert_no_queries do
      results.each { |showing| [ showing.cinema.name, showing.release.film.title ] }
    end
  end
end
