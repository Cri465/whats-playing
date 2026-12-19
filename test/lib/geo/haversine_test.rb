require "test_helper"

class Geo::HaversineTest < ActiveSupport::TestCase
  RITZY = [ 51.4613, -0.1156 ].freeze
  HACKNEY = [ 51.5470, -0.0552 ].freeze

  test "the same point is zero miles away" do
    assert_equal 0.0, Geo::Haversine.distance_miles(*RITZY, *RITZY)
  end

  test "Ritzy to Hackney is about 6.47 miles" do
    assert_in_delta 6.47, Geo::Haversine.distance_miles(*RITZY, *HACKNEY), 0.05
  end

  test "distance is the same in both directions" do
    assert_equal Geo::Haversine.distance_miles(*RITZY, *HACKNEY),
                 Geo::Haversine.distance_miles(*HACKNEY, *RITZY)
  end

  def sql_distance(latitude, longitude)
    sql = Geo::Haversine.distance_sql(latitude: latitude, longitude: longitude)
    ActiveRecord::Base.connection.select_value(
      "SELECT #{sql} FROM (VALUES (51.5470, -0.0552)) AS cinemas(latitude, longitude)"
    ).to_f
  end

  test "SQL distance agrees with the Ruby distance" do
    assert_in_delta Geo::Haversine.distance_miles(*RITZY, *HACKNEY), sql_distance(*RITZY), 0.01
  end

  test "SQL distance for the same point is zero, not an error" do
    assert_equal 0.0, sql_distance(*HACKNEY)
  end

  test "SQL distance rejects values that are not numbers" do
    assert_raises(ArgumentError) { Geo::Haversine.distance_sql(latitude: "51.5); drop table cinemas", longitude: 0) }
  end

  test "SQL distance rejects a table name that is not a plain identifier" do
    assert_raises(ArgumentError) { Geo::Haversine.distance_sql(latitude: 51.5, longitude: 0, table: "cinemas; drop table x") }
  end
end
