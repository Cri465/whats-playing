require "test_helper"

class Scrapers::BaseTest < ActiveSupport::TestCase
  test "fetch_showings is abstract" do
    scraper = Scrapers::Base.new(chain: create_chain)

    assert_raises(NotImplementedError) { scraper.fetch_showings([]) }
  end

  test "exposes the chain it was built for" do
    chain = create_chain

    assert_equal chain, Scrapers::Base.new(chain: chain).chain
  end

  test "ShowingData is a value object with no persistence" do
    data = Scrapers::ShowingData.new(
      cinema_site_slug: "the-ritzy", raw_title: "Vertigo",
      starts_at: Time.utc(2026, 10, 3, 19, 30), screen_name: "Screen 1",
      formats: [ "4K" ], booking_url: "https://example.test/book", external_id: "ph-1"
    )

    assert_equal "the-ritzy", data.cinema_site_slug
    assert_not data.respond_to?(:save)
    assert_equal data, data.with(raw_title: "Vertigo")
  end
end
