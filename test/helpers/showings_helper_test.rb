require "test_helper"

class ShowingsHelperTest < ActionView::TestCase
  include ShowingsHelper
  include Factories

  test "renders an engagement window as an open-ended lower bound" do
    # ends_on is the publishing horizon, not a closing date. Saying "ends" here
    # would make every healthy engagement look like it is about to close, which
    # is exactly the false alarm this application exists to prevent.
    release = create_release(starts_on: Date.new(2026, 10, 3), ends_on: Date.new(2026, 10, 14))

    text = engagement_window(release)

    assert_match(/at least/, text)
    assert_match("14 October", text)
    assert_no_match(/\bends\b/i, text)
  end

  test "renders a single-day engagement without a range" do
    release = create_release(starts_on: Date.new(2026, 10, 3), ends_on: Date.new(2026, 10, 3))

    assert_match("3 October", engagement_window(release))
    assert_no_match(/at least/, engagement_window(release))
  end

  test "badges a re-release" do
    showing = create_showing(release: create_release(kind: "re_release"))

    assert_includes showing_badges(showing), "Re-release"
  end

  test "badges a special event" do
    showing = create_showing(release: create_release(kind: "special"))

    assert_includes showing_badges(showing), "Special"
  end

  test "does not badge an ordinary wide release" do
    showing = create_showing(release: create_release(kind: "wide"))

    assert_empty showing_badges(showing)
  end

  test "includes formats in the badges" do
    showing = create_showing(release: create_release(kind: "re_release"), formats: [ "70mm", "Q&A" ])

    badges = showing_badges(showing)

    assert_includes badges, "70mm"
    assert_includes badges, "Q&A"
  end
end
