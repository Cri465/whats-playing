require "test_helper"

class ChainTest < ActiveSupport::TestCase
  test "requires a name, slug, scraper_key and base_url" do
    chain = Chain.new

    assert_not chain.valid?
    assert_includes chain.errors.attribute_names, :name
    assert_includes chain.errors.attribute_names, :slug
    assert_includes chain.errors.attribute_names, :scraper_key
    assert_includes chain.errors.attribute_names, :base_url
  end

  test "slug is unique" do
    create_chain(slug: "curzon")
    duplicate = Chain.new(name: "Other", slug: "curzon", scraper_key: "fixture",
                          base_url: "https://example.test")

    assert_not duplicate.valid?
    assert_includes duplicate.errors.attribute_names, :slug
  end

  test "defaults to active with a 24 hour refresh interval" do
    chain = create_chain

    assert chain.active?
    assert_equal 24, chain.refresh_interval_hours
  end

  test "refresh_interval_hours must be positive" do
    chain = Chain.new(refresh_interval_hours: 0)

    assert_not chain.valid?
    assert_includes chain.errors.attribute_names, :refresh_interval_hours
  end

  test "active scope excludes inactive chains" do
    live = create_chain(slug: "live")
    create_chain(slug: "dead", active: false)

    assert_equal [ live ], Chain.active.to_a
  end

  test "destroying a chain destroys its film_aliases, cinemas and scrape_runs" do
    chain = create_chain
    cinema = create_cinema(chain: chain)
    scrape_run = create_scrape_run(chain: chain)
    film_alias = FilmAlias.create!(raw_title: "Test Film", source_chain: chain)

    assert_difference -> { FilmAlias.count } => -1,
                      -> { Cinema.count } => -1,
                      -> { ScrapeRun.count } => -1 do
      chain.destroy!
    end
  end
end
