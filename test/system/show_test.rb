require "application_system_test_case"

class ShowTest < ApplicationSystemTestCase
  test "a showing needs both a month and a day" do
    assert_raises(ArgumentError) { show films(:vertigo) }
    assert_raises(ArgumentError) { show films(:vertigo), 6 }
    assert_equal Time.zone.local(2027, 6, 2, 19), show(films(:vertigo), 6, 2).starts_at
  end
end
