require "test_helper"

class ScrapersBaseTest < ActiveSupport::TestCase
  include EmptyDatabase
  class Dummy < Scrapers::Base; end

  test "ShowingData defaults" do
    starts_at = Time.zone.local(2026, 7, 1, 19, 30)
    data = Scrapers::ShowingData.new(cinema_site_slug: "x", raw_title: "Vertigo", starts_at: starts_at)
    assert_equal "", data.screen_name
    assert_equal [], data.formats
    assert_nil data.booking_url
    assert_nil data.external_id
  end

  test "ShowingData requires its core fields" do
    assert_raises(ArgumentError) { Scrapers::ShowingData.new(raw_title: "Vertigo") }
  end

  test "Base keeps its chain" do
    chain = create_chain
    assert_equal chain, Dummy.new(chain: chain).chain
  end

  test "fetch_showings must be implemented, naming the subclass" do
    error = assert_raises(NotImplementedError) { Dummy.new(chain: create_chain).fetch_showings([], from: Date.current, to: Date.current) }
    assert_includes error.message, "ScrapersBaseTest::Dummy"
  end

  test "listings_url must be implemented, naming the subclass" do
    error = assert_raises(NotImplementedError) { Dummy.new(chain: create_chain).listings_url(create_cinema) }
    assert_includes error.message, "ScrapersBaseTest::Dummy"
  end
end
