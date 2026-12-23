require "test_helper"

class NearbyCinemasQueryTest < ActiveSupport::TestCase
  include EmptyDatabase
  # Leicester Square; the cinemas below are roughly 1 and 19 miles away.
  LAT = 51.5114
  LON = -0.1281

  def query(latitude: LAT, longitude: LON, **options) = NearbyCinemasQuery.new(latitude:, longitude:, **options)

  def cinema_at(latitude, longitude, **attrs)
    create_cinema(latitude:, longitude:, site_slug: "s#{next_builder_number}", **attrs)
  end

  test "gives the cinemas within the radius, nearest first, then by name" do
    far = cinema_at(51.7500, -0.3400)
    b = cinema_at(51.5200, -0.1000, name: "B")
    a = cinema_at(51.5200, -0.1000, name: "A")
    nearest = cinema_at(51.5120, -0.1280, name: "Z")

    assert_equal [ nearest, a, b ], query.results.to_a
    assert_equal [ nearest, a, b, far ], query(radius: 50).results.to_a
  end

  test "each cinema has its distance, as the Ruby calculation gives it" do
    cinema = cinema_at(51.5200, -0.1000)
    expected = Geo::Haversine.distance_miles(LAT, LON, 51.52, -0.1)
    assert_in_delta expected, query.results.find(cinema.id).distance_miles, 0.05
  end

  test "leaves out cinemas whose listings can't be fetched or that have no position" do
    cinema_at(LAT, LON, active: false)
    cinema_at(LAT, LON, chain: create_chain(active: false))
    cinema_at(LAT, LON).update!(site_slug: nil)
    cinema_at(nil, LON)
    cinema_at(LAT, nil)
    assert_empty query(radius: 500).results.to_a
  end

  test "the radius defaults to 10 and is kept to 1 through 500" do
    assert_equal [ 10, 10, 1, 500, 5 ], [ nil, "junk", "0", "99999", "5.7" ].map { |radius| query(radius: radius).radius }
  end

  test "coordinates may be text, and impossible ones are rejected" do
    cinema = cinema_at(LAT, LON)
    assert_equal [ cinema ], query(latitude: LAT.to_s, longitude: LON.to_s).results.to_a
    [ [ nil, LON ], [ LAT, "" ], [ "abc", LON ], [ 91, LON ], [ LAT, -181 ], [ "NaN", LON ], [ LAT, "1e999" ], [ { "a" => 1 }, LON ] ].each do |latitude, longitude|
      assert_raises(ArgumentError, [ latitude, longitude ].inspect) { query(latitude:, longitude:) }
    end
  end

  test "reading the chains adds no query per cinema" do
    3.times { cinema_at(LAT, LON) }
    results = query.results.load
    assert_no_queries { results.each { |cinema| cinema.chain.name } }
  end
end
