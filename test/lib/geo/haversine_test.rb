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
end
