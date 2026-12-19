require "test_helper"

class Showings::ImporterTest < ActiveSupport::TestCase
  class FakeScraper
    attr_reader :cinemas

    def initialize(rows)
      @rows = rows
    end

    def fetch_showings(cinemas)
      @cinemas = cinemas
      @rows
    end
  end

  NOW = Time.zone.local(2026, 6, 1, 12, 0, 0)

  setup do
    travel_to NOW
    @chain = create_chain
    @cinema = create_cinema(chain: @chain, site_slug: "ritzy")
    @film = create_film(title: "Vertigo", year: 1958)
  end

  def row(**attrs)
    Scrapers::ShowingData.new(**{ cinema_site_slug: "ritzy", raw_title: "Vertigo", starts_at: NOW + 2.days }.merge(attrs))
  end

  def import(*rows, chain: @chain)
    Showings::Importer.call(chain: chain, scraper: FakeScraper.new(rows))
  end

  test "saves a showing with its release, run, formats, booking url and external id" do
    run = import(row(raw_title: "Vertigo - 4K restoration", formats: [ "4K restoration", "35mm" ], screen_name: "Screen 1",
                     booking_url: "https://example.com/b/1", external_id: "x1"))

    showing = Showing.sole
    assert_equal @cinema, showing.cinema
    assert_equal run, showing.scrape_run
    assert_equal @film, showing.release.film
    assert_equal "re_release", showing.release.kind
    assert_equal [ "4K restoration", "35mm" ], showing.formats
    assert_equal "Screen 1", showing.screen_name
    assert_equal "https://example.com/b/1", showing.booking_url
    assert_equal "x1", showing.external_id
    assert_equal NOW + 2.days, showing.starts_at
  end

  test "the run succeeds with counts and both times" do
    run = import(row)

    assert_equal "succeeded", run.status
    assert_equal @chain, run.chain
    assert_equal 1, run.showings_created
    assert_equal 0, run.showings_updated
    assert_equal NOW, run.started_at
    assert_equal NOW, run.finished_at
    assert run.persisted?
  end

  class RegisteredScraper < Scrapers::Base
    def fetch_showings(_cinemas)
      [ Scrapers::ShowingData.new(cinema_site_slug: "ritzy", raw_title: "Vertigo", starts_at: Time.zone.local(2026, 6, 3, 19)) ]
    end
  end

  test "without a scraper it uses the registry" do
    Scrapers::Registry.register("importer_test", RegisteredScraper)
    chain = create_chain(scraper_key: "importer_test")
    create_cinema(chain: chain, site_slug: "ritzy")

    run = Showings::Importer.call(chain: chain)

    assert_equal "succeeded", run.status
    assert_equal 1, Showing.count
  end

  test "importing twice adds nothing and counts updates" do
    import(row)
    run = nil
    assert_no_difference "Showing.count" do
      run = import(row)
    end
    assert_equal 0, run.showings_created
    assert_equal 1, run.showings_updated
  end

  test "importing twice with no screen name adds nothing" do
    [ "", nil ].each do |screen_name|
      import(row(screen_name: screen_name))
      assert_no_difference "Showing.count" do
        import(row(screen_name: screen_name))
      end
    end
  end

  test "a changed booking url is updated" do
    import(row(booking_url: "https://example.com/old"))
    import(row(booking_url: "https://example.com/new"))
    assert_equal "https://example.com/new", Showing.sole.booking_url
  end

  test "only active cinemas with a site slug are passed to the scraper" do
    create_cinema(chain: @chain, site_slug: "closed", active: false)
    create_cinema(chain: @chain, site_slug: nil)
    create_cinema(site_slug: "elsewhere")
    scraper = FakeScraper.new([])
    Showings::Importer.call(chain: @chain, scraper: scraper)
    assert_equal [ @cinema ], scraper.cinemas
  end

  test "with no cinemas to fetch the scraper isn't called" do
    chain = create_chain
    create_cinema(chain: chain, site_slug: nil)
    scraper = Object.new
    scraper.define_singleton_method(:fetch_showings) { |_| raise "called" }
    run = Showings::Importer.call(chain: chain, scraper: scraper)
    assert_equal "succeeded", run.status
  end

  test "rows are processed in start time order so a run of days is one release" do
    import(row(starts_at: NOW + 40.days), row(starts_at: NOW + 20.days), row(starts_at: NOW))
    assert_equal 1, Release.count
    assert_equal 3, Showing.count
  end

  test "unusable rows are each skipped and counted, and the others are saved" do
    run = import(
      row(cinema_site_slug: "nowhere", raw_title: "Venue Unknown Film"),
      row(raw_title: "  "),
      row(raw_title: nil),
      row(starts_at: nil),
      row(raw_title: "Completely Unmatched Picture"),
      row
    )

    assert_equal "succeeded", run.status
    assert_equal 5, run.showings_skipped
    assert_equal 1, run.showings_created
    assert_equal 1, Showing.count
  end

  test "an unmatched film leaves an unmatched alias" do
    import(row(raw_title: "Completely Unmatched Picture"))
    assert_nil FilmAlias.find_by!(source_chain: @chain, raw_title: "Completely Unmatched Picture").film
  end

  test "a row from an unknown venue never creates an alias" do
    import(row(cinema_site_slug: "nowhere", raw_title: "Venue Unknown Film"))
    assert_not FilmAlias.exists?(raw_title: "Venue Unknown Film")
  end
end
