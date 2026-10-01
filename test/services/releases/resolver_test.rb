require "test_helper"

class Releases::ResolverTest < ActiveSupport::TestCase
  setup do
    @film = create_film(title: "Vertigo", year: 1958)
  end

  def resolve(date, kind: "re_release", film: @film)
    Releases::Resolver.call(film: film, kind: kind, date: date)
  end

  test "creates a release with a single-day window for the first showing" do
    release = resolve(Date.new(2026, 10, 3))

    assert_predicate release, :persisted?
    assert_equal @film, release.film
    assert_equal "re_release", release.kind
    assert_equal Date.new(2026, 10, 3), release.starts_on
    assert_equal Date.new(2026, 10, 3), release.ends_on
  end

  test "reuses the release for a date inside the window" do
    first = resolve(Date.new(2026, 10, 3))
    resolve(Date.new(2026, 10, 10))
    again = resolve(Date.new(2026, 10, 6))

    assert_equal first, again
    assert_equal 1, Release.count
  end

  test "widens ends_on for a later date within the gap threshold" do
    first = resolve(Date.new(2026, 10, 3))
    second = resolve(Date.new(2026, 10, 3) + Releases::Resolver::GAP_DAYS)

    assert_equal first, second
    assert_equal Date.new(2026, 10, 3) + Releases::Resolver::GAP_DAYS, second.reload.ends_on
    assert_equal 1, Release.count
  end

  test "widens starts_on for an earlier date within the gap threshold" do
    first = resolve(Date.new(2026, 10, 20))
    second = resolve(Date.new(2026, 10, 5))

    assert_equal first, second
    assert_equal Date.new(2026, 10, 5), second.reload.starts_on
    assert_equal Date.new(2026, 10, 20), second.ends_on
  end

  test "creates a second release once the gap is exceeded" do
    first = resolve(Date.new(2026, 10, 3))
    second = resolve(Date.new(2026, 10, 3) + Releases::Resolver::GAP_DAYS + 1)

    assert_not_equal first, second
    assert_equal 2, Release.count
  end

  test "a re-release three years later is a separate release" do
    # The case that motivates the gap rule.
    first = resolve(Date.new(2026, 10, 3))
    second = resolve(Date.new(2029, 10, 3))

    assert_not_equal first, second
    assert_equal Date.new(2026, 10, 3), first.reload.ends_on
    assert_equal Date.new(2029, 10, 3), second.starts_on
  end

  test "a long engagement never fragments while showings keep arriving" do
    start = Date.new(2026, 1, 5)
    26.times { |week| resolve(start + (week * 7), kind: "wide") }

    assert_equal 1, Release.where(kind: "wide").count
    release = Release.find_by!(kind: "wide")
    assert_equal start, release.starts_on
    assert_equal start + (25 * 7), release.ends_on
  end

  test "different kinds on the same date yield different releases" do
    wide = resolve(Date.new(2026, 10, 3), kind: "wide")
    special = resolve(Date.new(2026, 10, 3), kind: "special")

    assert_not_equal wide, special
    assert_equal 2, Release.count
  end

  test "different films never share a release" do
    other = create_film(title: "Heat", year: 1995)

    assert_not_equal resolve(Date.new(2026, 10, 3)),
                     resolve(Date.new(2026, 10, 3), film: other)
  end

  test "picks the nearest release when two are within the threshold" do
    early = create_release(film: @film, kind: "re_release",
                           starts_on: Date.new(2026, 1, 1), ends_on: Date.new(2026, 1, 5))
    late = create_release(film: @film, kind: "re_release",
                          starts_on: Date.new(2026, 2, 1), ends_on: Date.new(2026, 2, 5))

    assert_equal late, resolve(Date.new(2026, 1, 28))
    assert_equal early, resolve(Date.new(2026, 1, 8))
  end

  test "rejects a kind Release does not accept" do
    assert_raises(ArgumentError) { resolve(Date.new(2026, 10, 3), kind: "sing_along") }
  end
end
