require "test_helper"

class Scrapers::RegistryTest < ActiveSupport::TestCase
  test "resolves a registered key to its class" do
    assert_equal Scrapers::Fixture, Scrapers::Registry.lookup("fixture")
  end

  test "raises a descriptive error for an unknown key" do
    error = assert_raises(Scrapers::Registry::UnknownScraper) do
      Scrapers::Registry.lookup("nope")
    end

    assert_match "nope", error.message
  end

  test "builds a scraper for a chain using its scraper_key" do
    chain = create_chain(scraper_key: "fixture")

    scraper = Scrapers::Registry.for(chain)

    assert_instance_of Scrapers::Fixture, scraper
    assert_equal chain, scraper.chain
  end

  test "keys returns every registered key" do
    assert_includes Scrapers::Registry.keys, "fixture"
  end
end
