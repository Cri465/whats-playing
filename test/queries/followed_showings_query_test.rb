require "test_helper"

class FollowedShowingsQueryTest < ActiveSupport::TestCase
  setup { @user = users(:jo) }

  def query(**options)
    FollowedShowingsQuery.new(user: @user, **options)
  end

  def follow(*cinemas) = cinemas.each { |cinema| @user.follow(cinema) }

  def show(cinema, starts_at: 2.days.from_now, release: releases(:vertigo_rerelease), **attrs)
    Showing.create!(cinema: cinema, starts_at: starts_at, release: release, **attrs)
  end

  def release_of(kind, film: films(:alien)) = film.releases.create!(kind: kind, starts_on: Date.new(2026, 6, 1))

  test "gives showings at the user's followed cinemas only, wherever they are" do
    cinemas(:vue_leeds).update!(latitude: nil, longitude: nil)
    followed = cinemas(:vue_hull, :vue_leeds, :curzon_soho)
    follow(*followed)
    expected = followed.map { |cinema| show(cinema) }
    show(chains(:vue).cinemas.create!(name: "Followed by nobody"))
    assert_includes users(:sam).cinemas, showings(:vertigo_at_odeon_hull).cinema # followed by someone else

    assert_equal expected.to_set, query.results.to_set
  end

  test "following nothing gives nothing" do
    assert_empty query.results
  end

  test "orders by start time, then cinema name" do
    hull, leeds = cinemas(:vue_hull, :vue_leeds)
    follow(hull, leeds)
    start = 2.days.from_now.change(usec: 0)
    later = show(hull, starts_at: start + 1.hour)
    second = show(leeds, starts_at: start)
    first = show(hull, starts_at: start)

    assert_equal [ first, second, later ], query.results.to_a
  end

  test "excludes withdrawn showings" do
    cinema = cinemas(:vue_hull)
    follow(cinema)
    live = show(cinema)
    show(cinema, withdrawn_at: Time.current)

    assert_equal [ live ], query.results.to_a
  end

  test "reading film and cinema from many results adds no queries per row" do
    cinemas(:vue_hull, :vue_leeds, :curzon_soho).each do |cinema|
      follow(cinema)
      show(cinema)
    end
    results = query.results

    queries = []
    callback = ->(*, payload) { queries << payload[:sql] unless payload[:name] == "SCHEMA" }
    ActiveSupport::Notifications.subscribed(callback, "sql.active_record") do
      results.each { |showing| [ showing.cinema.name, showing.release.film.title ] }
    end

    assert_operator queries.size, :<=, 4, queries.join("\n")
  end

  test "counting agrees with loading" do
    cinemas(:vue_hull, :vue_leeds, :curzon_soho).each do |cinema|
      follow(cinema)
      show(cinema)
    end
    results = query.results

    assert_equal 3, results.to_a.size
    assert_equal 3, results.count
  end

  test "days includes the first day, through 23:59 on the last" do
    cinema = cinemas(:vue_hull)
    follow(cinema)
    from = Date.new(2026, 7, 1)
    before = show(cinema, starts_at: Time.zone.local(2026, 6, 30, 23, 59))
    first = show(cinema, starts_at: Time.zone.local(2026, 7, 1, 0, 0))
    last = show(cinema, starts_at: Time.zone.local(2026, 7, 3, 23, 59))
    after = show(cinema, starts_at: Time.zone.local(2026, 7, 4, 0, 0))

    results = query(from: from, days: 3).results.to_a

    assert_equal [ first, last ], results
    assert_not_includes results, before
    assert_not_includes results, after
  end

  test "kinds: nil gives all, one or several filter" do
    cinema = cinemas(:vue_hull)
    follow(cinema)
    wide = show(cinema, release: release_of("wide"))
    re_release = show(cinema, release: release_of("re_release"))
    preview = show(cinema, release: release_of("preview"))

    assert_equal [ wide, re_release, preview ].to_set, query.results.to_set
    assert_equal [ re_release ], query(kinds: [ "re_release" ]).results.to_a
    assert_equal [ wide, preview ].to_set, query(kinds: %w[wide preview]).results.to_set
  end

  test "an unknown kind is ignored" do
    cinema = cinemas(:vue_hull)
    follow(cinema)
    wide = show(cinema, release: release_of("wide"))
    show(cinema, release: release_of("preview"))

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
    visible, closed, off_chain = cinemas(:vue_hull, :vue_leeds, :curzon_soho)
    follow(visible, closed, off_chain)
    showing, * = [ visible, closed, off_chain ].map { |cinema| show(cinema) }
    assert_equal 3, query.results.count
    closed.update!(active: false)
    off_chain.chain.update!(active: false)

    assert_equal [ showing ], query.results.to_a
  end

  test "by_day groups by London date, in order" do
    cinema = cinemas(:vue_hull)
    follow(cinema)
    from = Date.new(2026, 7, 1)
    late_utc = show(cinema, starts_at: Time.utc(2026, 7, 1, 22, 30))
    next_day = show(cinema, starts_at: Time.utc(2026, 7, 1, 23, 30))
    earlier = show(cinema, starts_at: Time.utc(2026, 7, 1, 9, 0))

    by_day = query(from: from, days: 3).by_day

    assert_equal [ Date.new(2026, 7, 1), Date.new(2026, 7, 2) ], by_day.keys
    assert_equal [ earlier, late_utc ], by_day[Date.new(2026, 7, 1)]
    assert_equal [ next_day ], by_day[Date.new(2026, 7, 2)]
  end

  test "premium: true gives only premium screens" do
    cinema = cinemas(:vue_hull)
    follow(cinema)
    ordinary = show(cinema)
    premium = show(cinema, premium_screen: true)

    assert_equal [ premium ], query(premium: true).results.to_a
    assert_equal [ ordinary, premium ].to_set, query.results.to_set
  end

  test "film: gives only that film, and combines with kinds and premium" do
    cinema = cinemas(:vue_hull)
    follow(cinema)
    film = films(:hamlet)
    wide = show(cinema, release: release_of("wide", film: film), premium_screen: true)
    preview = show(cinema, release: release_of("preview", film: film))
    show(cinema, release: release_of("wide"), premium_screen: true)

    assert_equal [ wide, preview ].to_set, query(film: film).results.to_set
    assert_equal [ wide ], query(film: film, premium: true, kinds: "wide").results.to_a
  end
end
