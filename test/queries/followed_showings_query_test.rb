require "test_helper"

class FollowedShowingsQueryTest < ActiveSupport::TestCase
  include EmptyDatabase
  setup { @user = create_user }

  def query(**options)
    FollowedShowingsQuery.new(user: @user, **options)
  end

  def followed_cinema(**attrs)
    create_cinema(**attrs).tap { |cinema| @user.follow(cinema) }
  end

  def release_of(kind)
    create_release(kind: kind, film: create_film(title: "#{kind} film"))
  end

  test "gives showings at the user's followed cinemas only, wherever they are" do
    hull = create_showing(cinema: followed_cinema(latitude: 53.74, longitude: -0.33))
    penzance = create_showing(cinema: followed_cinema(latitude: 50.12, longitude: -5.53))
    unplaced = create_showing(cinema: followed_cinema)
    create_showing
    create_showing.tap { |showing| create_user.follow(showing.cinema) }

    assert_equal [ hull, penzance, unplaced ].to_set, query.results.to_set
  end

  test "following nothing gives nothing" do
    create_showing
    assert_empty query.results
  end

  test "orders by start time, then cinema name" do
    odeon = followed_cinema(name: "ODEON Hull")
    vue = followed_cinema(name: "Vue Hull")
    start = 2.days.from_now.change(usec: 0)
    later = create_showing(cinema: odeon, starts_at: start + 1.hour)
    second = create_showing(cinema: vue, starts_at: start)
    first = create_showing(cinema: odeon, starts_at: start)

    assert_equal [ first, second, later ], query.results.to_a
  end

  test "excludes withdrawn showings" do
    cinema = followed_cinema
    live = create_showing(cinema: cinema)
    create_showing(cinema: cinema, withdrawn_at: Time.current)

    assert_equal [ live ], query.results.to_a
  end

  test "reading film and cinema from many results adds no queries per row" do
    3.times { create_showing(cinema: followed_cinema) }
    results = query.results

    queries = []
    callback = ->(*, payload) { queries << payload[:sql] unless payload[:name] == "SCHEMA" }
    ActiveSupport::Notifications.subscribed(callback, "sql.active_record") do
      results.each { |showing| [ showing.cinema.name, showing.release.film.title ] }
    end

    assert_operator queries.size, :<=, 4, queries.join("\n")
  end

  test "counting agrees with loading" do
    3.times { create_showing(cinema: followed_cinema) }
    results = query.results

    assert_equal 3, results.to_a.size
    assert_equal 3, results.count
  end

  test "days includes the first day, through 23:59 on the last" do
    cinema = followed_cinema
    from = Date.new(2026, 7, 1)
    before = create_showing(cinema: cinema, starts_at: Time.zone.local(2026, 6, 30, 23, 59))
    first = create_showing(cinema: cinema, starts_at: Time.zone.local(2026, 7, 1, 0, 0))
    last = create_showing(cinema: cinema, starts_at: Time.zone.local(2026, 7, 3, 23, 59))
    after = create_showing(cinema: cinema, starts_at: Time.zone.local(2026, 7, 4, 0, 0))

    results = query(from: from, days: 3).results.to_a

    assert_equal [ first, last ], results
    assert_not_includes results, before
    assert_not_includes results, after
  end

  test "kinds: nil gives all, one or several filter" do
    cinema = followed_cinema
    wide = create_showing(cinema: cinema, release: release_of("wide"))
    re_release = create_showing(cinema: cinema, release: release_of("re_release"))
    preview = create_showing(cinema: cinema, release: release_of("preview"))

    assert_equal [ wide, re_release, preview ].to_set, query.results.to_set
    assert_equal [ re_release ], query(kinds: [ "re_release" ]).results.to_a
    assert_equal [ wide, preview ].to_set, query(kinds: %w[wide preview]).results.to_set
  end

  test "an unknown kind is ignored" do
    cinema = followed_cinema
    wide = create_showing(cinema: cinema, release: release_of("wide"))
    create_showing(cinema: cinema, release: release_of("preview"))

    search = query(kinds: %w[wide nonsense])

    assert_equal [ "wide" ], search.kinds
    assert_equal [ wide ], search.results.to_a
  end

  JUNK = [ "abc", nil, "", "1e999", "NaN", { "a" => 1 } ].freeze

  test "junk days gives the default of 7" do
    JUNK.each { |junk| assert_equal 7, query(days: junk).days, junk.inspect }
  end

  test "days is kept to 1 through 90 and truncated to a whole number" do
    assert_equal 1, query(days: "-5").days
    assert_equal 1, query(days: "0").days
    assert_equal 90, query(days: "99999").days
    assert_equal 5, query(days: "5.7").days
  end

  test "excludes inactive cinemas and cinemas on inactive chains" do
    visible = create_showing(cinema: followed_cinema)
    create_showing(cinema: followed_cinema(active: false))
    create_showing(cinema: followed_cinema(chain: create_chain(active: false)))

    assert_equal [ visible ], query.results.to_a
  end

  test "by_day groups by London date, in order" do
    cinema = followed_cinema
    from = Date.new(2026, 7, 1)
    late_utc = create_showing(cinema: cinema, starts_at: Time.utc(2026, 7, 1, 22, 30))
    next_day = create_showing(cinema: cinema, starts_at: Time.utc(2026, 7, 1, 23, 30))
    earlier = create_showing(cinema: cinema, starts_at: Time.utc(2026, 7, 1, 9, 0))

    by_day = query(from: from, days: 3).by_day

    assert_equal [ Date.new(2026, 7, 1), Date.new(2026, 7, 2) ], by_day.keys
    assert_equal [ earlier, late_utc ], by_day[Date.new(2026, 7, 1)]
    assert_equal [ next_day ], by_day[Date.new(2026, 7, 2)]
  end

  test "premium: true gives only premium screens" do
    cinema = followed_cinema
    ordinary = create_showing(cinema: cinema)
    premium = create_showing(cinema: cinema, premium_screen: true)

    assert_equal [ premium ], query(premium: true).results.to_a
    assert_equal [ ordinary, premium ].to_set, query.results.to_set
  end

  test "film: gives only that film, and combines with kinds and premium" do
    cinema = followed_cinema
    film = create_film(title: "Dune")
    wide = create_showing(cinema: cinema, release: create_release(film: film, kind: "wide"), premium_screen: true)
    preview = create_showing(cinema: cinema, release: create_release(film: film, kind: "preview"))
    create_showing(cinema: cinema, release: release_of("wide"), premium_screen: true)

    assert_equal [ wide, preview ].to_set, query(film: film).results.to_set
    assert_equal [ wide ], query(film: film, premium: true, kinds: "wide").results.to_a
  end
end
