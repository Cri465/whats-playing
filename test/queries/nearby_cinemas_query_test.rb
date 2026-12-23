require "test_helper"

class NearbyCinemasQueryTest < ActiveSupport::TestCase
  # Truro, far from every fixture; the cinemas below are roughly 1 and 19 miles away.
  LAT = 50.2632
  LON = -5.0510

  def query(latitude: LAT, longitude: LON, **options) = NearbyCinemasQuery.new(latitude:, longitude:, **options)

  def cinema_at(latitude, longitude, name: "Cinema", chain: chains(:odeon), **attrs)
    chain.cinemas.create!(latitude:, longitude:, name:, site_slug: "s#{chain.cinemas.count}", **attrs)
  end

  test "gives the cinemas within the radius, nearest first, then by name" do
    far = cinema_at(50.5018, -5.2629)
    b = cinema_at(50.2718, -5.0229, name: "B")
    a = cinema_at(50.2718, -5.0229, name: "A")
    nearest = cinema_at(50.2638, -5.0509, name: "Z")

    assert_equal [ nearest, a, b ], query.results.to_a
    assert_equal [ nearest, a, b, far ], query(radius: 50).results.to_a
  end

  test "each cinema has its distance, as the Ruby calculation gives it" do
    cinema = cinema_at(50.2718, -5.0229)
    expected = Geo::Haversine.distance_miles(LAT, LON, 50.2718, -5.0229)
    assert_in_delta expected, query.results.find(cinema.id).distance_miles, 0.05
  end

  test "leaves out cinemas whose listings can't be fetched or that have no position" do
    cinema_at(LAT, LON, active: false)
    chains(:curzon).update!(active: false)
    cinema_at(LAT, LON, chain: chains(:curzon))
    cinema_at(LAT, LON).update!(site_slug: nil)
    cinema_at(nil, LON)
    cinema_at(LAT, nil)
    assert_equal cinemas(:odeon_hull, :vue_hull, :vue_leeds).to_set, query(radius: 500).results.to_set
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
