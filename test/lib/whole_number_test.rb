require "test_helper"

class WholeNumberTest < ActiveSupport::TestCase
  def parse(value) = WholeNumber.parse(value, default: 10, range: 1..500)

  test "a number is truncated and kept within the range" do
    assert_equal [ 5, 5, 1, 1, 500 ], [ "5", "5.7", "0", "-5", "99999" ].map { |value| parse(value) }
  end

  test "anything else gives the default" do
    [ "abc", nil, "", "1e999", "NaN", { "a" => 1 } ].each { |junk| assert_equal 10, parse(junk), junk.inspect }
  end
end
