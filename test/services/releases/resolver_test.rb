require "test_helper"

class Releases::ResolverTest < ActiveSupport::TestCase
  def resolve(film, date, kind: "wide")
    Releases::Resolver.call(film: film, kind: kind, date: date)
  end

  test "the first date makes a one-day release" do
    film = films(:alien)
    release = resolve(film, Date.new(2026, 6, 1))
    assert release.persisted?
    assert_equal film, release.film
    assert_equal "wide", release.kind
    assert_equal Date.new(2026, 6, 1), release.starts_on
    assert_equal Date.new(2026, 6, 1), release.ends_on
  end

  test "a date inside a release reuses it unchanged" do
    film = films(:alien)
    existing = Release.create!(film: film, starts_on: Date.new(2026, 6, 1), ends_on: Date.new(2026, 6, 10), kind: "wide")
    assert_no_difference "Release.count" do
      assert_equal existing, resolve(film, Date.new(2026, 6, 5))
    end
    assert_equal Date.new(2026, 6, 10), existing.reload.ends_on
  end

  test "a date 21 days after widens the release" do
    film = films(:alien)
    existing = Release.create!(film: film, starts_on: Date.new(2026, 6, 1), ends_on: Date.new(2026, 6, 10), kind: "wide")
    assert_equal existing, resolve(film, Date.new(2026, 7, 1))
    assert_equal Date.new(2026, 7, 1), existing.reload.ends_on
    assert_equal Date.new(2026, 6, 1), existing.starts_on
  end

  test "a date 21 days before widens the release" do
    film = films(:alien)
    existing = Release.create!(film: film, starts_on: Date.new(2026, 6, 22), ends_on: Date.new(2026, 6, 25), kind: "wide")
    assert_equal existing, resolve(film, Date.new(2026, 6, 1))
    assert_equal Date.new(2026, 6, 1), existing.reload.starts_on
    assert_equal Date.new(2026, 6, 25), existing.ends_on
  end

  test "a date 22 days after makes a new release" do
    film = films(:alien)
    existing = Release.create!(film: film, starts_on: Date.new(2026, 6, 1), ends_on: Date.new(2026, 6, 10), kind: "wide")
    release = resolve(film, Date.new(2026, 7, 2))
    assert_not_equal existing, release
    assert_equal Date.new(2026, 7, 2), release.starts_on
    assert_equal Date.new(2026, 7, 2), release.ends_on
    assert_equal Date.new(2026, 6, 10), existing.reload.ends_on
  end

  test "a date 22 days before makes a new release" do
    film = films(:alien)
    existing = Release.create!(film: film, starts_on: Date.new(2026, 6, 23), kind: "wide")
    release = resolve(film, Date.new(2026, 6, 1))
    assert_not_equal existing, release
    assert_equal Date.new(2026, 6, 23), existing.reload.starts_on
  end

  test "weekly dates for six months stay one release" do
    film = films(:alien)
    dates = (0..26).map { |week| Date.new(2026, 1, 1) + (week * 7) }
    releases = dates.map { |date| resolve(film, date) }
    assert_equal 1, releases.uniq.size
    assert_equal 1, film.releases.count
    release = releases.first.reload
    assert_equal dates.first, release.starts_on
    assert_equal dates.last, release.ends_on
  end

  test "different kinds never share a release" do
    film = films(:alien)
    wide = resolve(film, Date.new(2026, 6, 1), kind: "wide")
    special = resolve(film, Date.new(2026, 6, 1), kind: "special")
    assert_not_equal wide, special
    assert_equal "special", special.kind
  end

  test "different films never share a release" do
    first = resolve(films(:alien), Date.new(2026, 6, 1))
    second = resolve(films(:hamlet), Date.new(2026, 6, 1))
    assert_not_equal first, second
  end

  test "with two in reach the nearest wins" do
    film = films(:alien)
    early = Release.create!(film: film, starts_on: Date.new(2026, 6, 1), ends_on: Date.new(2026, 6, 1), kind: "wide")
    late = Release.create!(film: film, starts_on: Date.new(2026, 7, 1), ends_on: Date.new(2026, 7, 1), kind: "wide")
    assert_equal late, resolve(film, Date.new(2026, 6, 20))
    assert_equal early, resolve(film, Date.new(2026, 6, 10))
  end

  test "with two equally near the earlier wins" do
    film = films(:alien)
    early = Release.create!(film: film, starts_on: Date.new(2026, 6, 1), kind: "wide")
    Release.create!(film: film, starts_on: Date.new(2026, 6, 21), kind: "wide")
    assert_equal early, resolve(film, Date.new(2026, 6, 11))
  end

  test "an unknown kind raises ArgumentError" do
    assert_no_difference "Release.count" do
      assert_raises(ArgumentError) { resolve(films(:alien), Date.new(2026, 6, 1), kind: "blockbuster") }
    end
  end

  test "within_reach? is true inside a window and 21 days either side" do
    film = films(:alien)
    Release.create!(film: film, starts_on: Date.new(2026, 6, 22), ends_on: Date.new(2026, 7, 1), kind: "wide")
    [ Date.new(2026, 6, 22), Date.new(2026, 6, 25), Date.new(2026, 7, 1), Date.new(2026, 6, 1), Date.new(2026, 7, 22) ].each do |date|
      assert Releases::Resolver.within_reach?(film: film, kind: "wide", date: date), date.to_s
    end
  end

  test "within_reach? is false 22 days either side" do
    film = films(:alien)
    Release.create!(film: film, starts_on: Date.new(2026, 6, 22), ends_on: Date.new(2026, 7, 1), kind: "wide")
    [ Date.new(2026, 5, 31), Date.new(2026, 7, 23) ].each do |date|
      assert_not Releases::Resolver.within_reach?(film: film, kind: "wide", date: date), date.to_s
    end
  end

  test "within_reach? is false for another kind or another film" do
    film = films(:alien)
    Release.create!(film: film, starts_on: Date.new(2026, 6, 1), ends_on: Date.new(2026, 6, 10), kind: "wide")
    assert_not Releases::Resolver.within_reach?(film: film, kind: "re_release", date: Date.new(2026, 6, 5))
    assert_not Releases::Resolver.within_reach?(film: films(:hamlet), kind: "wide", date: Date.new(2026, 6, 5))
  end
end
