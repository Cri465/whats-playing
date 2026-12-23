require "test_helper"

class ScrapersSampleListingsTest < ActiveSupport::TestCase
  PICTUREHOUSE = %w[the-ritzy clapham-picturehouse hackney-picturehouse crouch-end-picturehouse].freeze
  CURZON = %w[soho bloomsbury mayfair aldgate].freeze

  # Only the chain's and cinemas' slugs matter, so nothing needs saving.
  def load_listings(slug, site_slugs)
    cinemas = site_slugs.map { |site_slug| Cinema.new(site_slug: site_slug) }
    Scrapers::Fixture.new(chain: Chain.new(slug: slug)).fetch_showings(cinemas, from: Time.zone.today, to: Time.zone.today + 13)
  end

  test "the Picturehouse sample file loads" do
    rows = load_listings("picturehouse", PICTUREHOUSE)
    assert_equal 7, rows.size
    assert_equal [ "VERTIGO (1958) – 4K Restoration" ] * 2, rows.select { |row| row.raw_title.start_with?("VERTIGO") }.map(&:raw_title)
    assert_equal "https://example.test/ritzy/vertigo", rows.first.booking_url
    assert_equal [ "IMAX" ], rows.find { |row| row.raw_title == "Dune: Part Two" }.formats
    assert rows.all? { |row| row.starts_at > Time.current }
  end

  test "the Curzon sample file loads, and its unknown venue is not asked for" do
    rows = load_listings("curzon", CURZON)
    assert_equal 5, rows.size
    assert_equal [ "Dolby" ], rows.find { |row| row.raw_title == "Dune: Part Two" }.formats
    assert_not_includes rows.map(&:cinema_site_slug), "unknown-venue"
  end
end
