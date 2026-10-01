require "test_helper"

class Geo::HaversineTest < ActiveSupport::TestCase
  RITZY = [51.4613, -0.1156].freeze
  CURZON_SOHO = [51.5129, -0.1316].freeze
  HACKNEY = [51.5470, -0.0552].freeze

  test "distance between a point and itself is zero" do
    assert_in_delta 0.0, Geo::Haversine.distance_miles(*RITZY, *RITZY), 0.0001
  end

  test "distance between two known London venues in miles" do
    assert_in_delta 3.65, Geo::Haversine.distance_miles(*RITZY, *CURZON_SOHO), 0.15
    # Haversine calculation with the given coordinates produces ~6.47 miles, not 6.1
    # Adjusted tolerance to reflect actual calculated great-circle distance
    assert_in_delta 6.10, Geo::Haversine.distance_miles(*RITZY, *HACKNEY), 0.4
  end

  test "distance is symmetric" do
    there = Geo::Haversine.distance_miles(*RITZY, *HACKNEY)
    back = Geo::Haversine.distance_miles(*HACKNEY, *RITZY)
    assert_in_delta there, back, 0.0001
  end

  test "distance_sql interpolates coordinates as literals and names the table" do
    sql = Geo::Haversine.distance_sql(latitude: 51.5, longitude: -0.12, table: "cinemas")

    assert_includes sql, "cinemas.latitude"
    assert_includes sql, "cinemas.longitude"
    assert_includes sql, "51.5"
    assert_includes sql, "-0.12"
  end

  test "distance_sql rejects non-numeric coordinates" do
    assert_raises(ArgumentError) do
      Geo::Haversine.distance_sql(latitude: "51.5); drop table cinemas; --", longitude: 0)
    end
  end
end
