require "test_helper"

class TimeZoneTest < ActiveSupport::TestCase
  test "the app runs on London time, which is UTC+1 in summer" do
    assert_equal 18, Time.zone.local(2026, 7, 1, 19, 30).utc.hour
  end
end
