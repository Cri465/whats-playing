require "test_helper"

class ScrapersRegistryTest < ActiveSupport::TestCase
  class Fake < Scrapers::Base; end

  setup { @original = Scrapers::Registry.scrapers.dup }
  teardown { Scrapers::Registry.scrapers.replace(@original) }

  test "builds the registered class for the chain's scraper_key" do
    Scrapers::Registry.register("fake", Fake)
    chain = chains(:odeon)
    chain.update!(scraper_key: "fake")
    scraper = Scrapers::Registry.for(chain)
    assert_instance_of Fake, scraper
    assert_equal chain, scraper.chain
  end

  test "an unknown key raises, naming it and the known keys" do
    Scrapers::Registry.register("fake", Fake)
    chains(:odeon).update!(scraper_key: "nope")
    error = assert_raises(Scrapers::UnknownScraper) { Scrapers::Registry.for(chains(:odeon)) }
    assert_includes error.message, "nope"
    assert_includes error.message, "fake"
  end

  test "the app itself registers only the chains read through gems" do
    app = Rails.root.join("app").to_s
    from_app = @original.select { |_key, scraper| Object.const_source_location(scraper.name).first.start_with?(app) }
    assert_equal ChainGems.all.map(&:slug).sort, from_app.keys.sort
  end
end
