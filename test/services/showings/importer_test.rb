require "test_helper"

class Showings::ImporterTest < ActiveSupport::TestCase
  # A scraper stub that returns whatever it was handed. No disk, no network.
  class StubScraper < Scrapers::Base
    def initialize(chain:, rows: [], error: nil)
      super(chain: chain)
      @rows = rows
      @error = error
    end

    def fetch_showings(_cinemas)
      raise @error if @error

      @rows
    end
  end

  setup do
    @chain = create_chain(slug: "picturehouse")
    @ritzy = create_cinema(chain: @chain, site_slug: "the-ritzy")
    @vertigo = create_film(title: "Vertigo", year: 1958)
    @anora = create_film(title: "Anora", year: 2026)
  end

  def row(raw_title: "VERTIGO (1958) – 4K Restoration", site_slug: "the-ritzy",
          starts_at: Time.utc(2026, 10, 3, 19, 30), screen_name: "Screen 1",
          formats: [], external_id: "x-1", booking_url: nil)
    Scrapers::ShowingData.new(cinema_site_slug: site_slug, raw_title:, starts_at:,
                              screen_name:, formats:, external_id:, booking_url:)
  end

  def import(rows: [], error: nil)
    Showings::Importer.call(chain: @chain,
                            scraper: StubScraper.new(chain: @chain, rows: rows, error: error))
  end

  # --- the happy path ---

  test "imports a showing and records the run" do
    run = import(rows: [ row ])

    assert_equal "succeeded", run.status
    assert_equal 1, run.showings_created
    assert_equal 0, run.showings_updated
    assert_not_nil run.finished_at

    showing = Showing.sole
    assert_equal @ritzy, showing.cinema
    assert_equal @vertigo, showing.release.film
    assert_equal Time.utc(2026, 10, 3, 19, 30), showing.starts_at
    assert_equal "Screen 1", showing.screen_name
    assert_equal run, showing.scrape_run
  end

  test "derives the release kind from decoration tokens" do
    import(rows: [ row ])

    assert_equal "re_release", Release.sole.kind
  end

  test "merges scraper formats with normalizer tokens" do
    create_film(title: "2001: A Space Odyssey", year: 1968)

    import(rows: [ row(raw_title: "2001: A Space Odyssey in 70mm", formats: [ "Dolby" ]) ])

    assert_equal [ "70mm", "Dolby" ].sort, Showing.sole.formats.sort
  end

  test "groups two showings of the same engagement under one release" do
    import(rows: [
      row(starts_at: Time.utc(2026, 10, 3, 19, 30), external_id: "x-1"),
      row(starts_at: Time.utc(2026, 10, 5, 14, 0), screen_name: "Screen 2", external_id: "x-2")
    ])

    assert_equal 1, Release.count
    assert_equal 2, Showing.count
    assert_equal Date.new(2026, 10, 5), Release.sole.ends_on
  end

  test "updates last_scraped_at for the cinemas it saw" do
    freeze_time do
      import(rows: [ row ])

      assert_equal Time.current.to_i, @ritzy.reload.last_scraped_at.to_i
    end
  end

  # --- idempotence ---

  test "re-importing identical data creates no duplicates" do
    # Review Focus 2: the real test of the unique index.
    import(rows: [ row ])
    second = import(rows: [ row ])

    assert_equal 1, Showing.count
    assert_equal 0, second.showings_created
    assert_equal 1, second.showings_updated
  end

  test "re-importing a screen-less showing creates no duplicates" do
    import(rows: [ row(screen_name: "") ])
    import(rows: [ row(screen_name: "") ])

    assert_equal 1, Showing.count
  end

  test "re-importing with nil screen_name creates no duplicates" do
    import(rows: [ row(screen_name: nil) ])
    import(rows: [ row(screen_name: nil) ])

    assert_equal 1, Showing.count
  end

  test "re-importing updates mutable fields in place" do
    import(rows: [ row(booking_url: "https://example.test/old") ])
    import(rows: [ row(booking_url: "https://example.test/new") ])

    assert_equal "https://example.test/new", Showing.sole.booking_url
  end

  # --- withdrawal ---

  test "a showing absent from a later run is withdrawn, not deleted" do
    import(rows: [ row(external_id: "x-1"), row(starts_at: Time.utc(2026, 10, 5, 14, 0),
                                                screen_name: "Screen 2", external_id: "x-2") ])
    assert_equal 2, Showing.live.count

    import(rows: [ row(external_id: "x-1") ])

    assert_equal 2, Showing.count
    assert_equal 1, Showing.live.count
    assert_equal "Screen 2", Showing.withdrawn.sole.screen_name
  end

  test "a withdrawn showing that reappears is restored" do
    import(rows: [ row ])
    import(rows: [])
    assert_equal 1, Showing.withdrawn.count

    import(rows: [ row ])

    assert_equal 0, Showing.withdrawn.count
    assert_equal 1, Showing.live.count
  end

  test "withdrawal only touches cinemas the run actually covered" do
    clapham = create_cinema(chain: @chain, name: "Clapham", site_slug: "clapham")
    import(rows: [ row, row(site_slug: "clapham", external_id: "x-9") ])

    import(rows: [ row ])

    assert_equal 1, Showing.where(cinema: clapham).live.count,
                 "a cinema the scraper returned nothing for must not be pruned"
  end

  test "a showing that has already happened is never withdrawn" do
    past = 2.days.ago.change(hour: 19, min: 30)
    import(rows: [ row(starts_at: past, external_id: "x-past") ])

    import(rows: [ row ])

    assert_equal 0, Showing.withdrawn.count,
                 "a past screening is absent from listings because it is over, not cancelled"
  end

  test "a live showing with null scrape_run_id is withdrawn if absent from new listings" do
    future = 3.days.from_now.change(hour: 19, min: 30)
    release = create_release(film: @anora, starts_on: future.to_date)
    showing = create_showing(release: release, cinema: @ritzy, starts_at: future, scrape_run_id: nil)

    import(rows: [ row ])

    assert_not_nil showing.reload.withdrawn_at,
                   "orphaned showings from pruned scrape runs must be withdrawable"
  end

  # --- unmatched and unknown input ---

  test "an unmatchable title is skipped and recorded as an unmatched alias" do
    run = import(rows: [ row(raw_title: "A Film Nobody Has Heard Of") ])

    assert_equal "succeeded", run.status
    assert_equal 0, Showing.count
    assert_equal 1, run.showings_skipped
    assert_includes FilmAlias.unmatched.pluck(:raw_title), "A Film Nobody Has Heard Of"
  end

  test "an unknown site_slug is skipped and counted, not raised" do
    # Review Focus 5: guaranteed the first time a chain adds a venue.
    run = import(rows: [ row(site_slug: "a-venue-we-have-never-seen"), row ])

    assert_equal "succeeded", run.status
    assert_equal 1, Showing.count
    assert_equal 1, run.showings_skipped
  end

  test "a row with a nil start time is skipped" do
    run = import(rows: [ row(starts_at: nil), row ])

    assert_equal "succeeded", run.status
    assert_equal 1, Showing.count
    assert_equal 1, run.showings_skipped
  end

  # --- failure ---

  test "a raising scraper marks the run failed and leaves prior data intact" do
    import(rows: [ row ])
    assert_equal 1, Showing.live.count

    run = import(error: RuntimeError.new("site redesigned"))

    assert_equal "failed", run.status
    assert_match "site redesigned", run.error_message
    assert_match "RuntimeError", run.error_message
    assert_not_nil run.finished_at
    assert_equal 1, Showing.live.count, "stale data beats missing data"
  end

  test "a nil raw_title mid-batch is skipped and the run succeeds" do
    rows = [ row(external_id: "x-1"), row(raw_title: nil, external_id: "x-2") ]

    run = Showings::Importer.call(
      chain: @chain,
      scraper: StubScraper.new(chain: @chain, rows: rows)
    )

    # A nil raw_title is skipped rather than fatal, so this run succeeds.
    assert_equal "succeeded", run.status
    assert_equal 1, Showing.count
  end

  test "a failure mid-batch rolls back everything it had written" do
    call_count = 0
    original_method = Releases::Resolver.method(:call)

    Releases::Resolver.define_singleton_method(:call) do |**kwargs|
      call_count += 1
      raise ActiveRecord::StatementInvalid, "constraint violation" if call_count == 2
      original_method.call(**kwargs)
    end

    rows = [ row(external_id: "x-1"), row(external_id: "x-2", starts_at: Time.utc(2026, 10, 4, 14, 0)) ]
    run = import(rows: rows)

    assert_equal "failed", run.status
    assert_match "constraint violation", run.error_message
    assert_equal 0, Showing.count, "first row's write must be rolled back"
  ensure
    Releases::Resolver.define_singleton_method(:call, original_method)
  end

  test "a database failure rolls the whole run back" do
    original_method = Releases::Resolver.method(:call)

    Releases::Resolver.define_singleton_method(:call) do |**kwargs|
      raise ActiveRecord::StatementInvalid, "boom"
    end

    run = import(rows: [ row ])

    assert_equal "failed", run.status
    assert_equal 0, Showing.count
    assert_equal 0, Release.count
  ensure
    Releases::Resolver.define_singleton_method(:call, original_method)
  end

  test "only active cinemas are scraped" do
    @ritzy.update!(active: false)

    run = import(rows: [ row ])

    assert_equal 0, Showing.count
    assert_equal 1, run.showings_skipped
  end

  test "defaults to the scraper the chain's scraper_key names" do
    run = Showings::Importer.call(chain: @chain)

    assert_equal "succeeded", run.status
  end

  test "a chain with an unknown scraper_key creates a failed ScrapeRun" do
    @chain.update!(scraper_key: "nonexistent")

    run = Showings::Importer.call(chain: @chain)

    assert_equal "failed", run.status
    assert_match(/no scraper registered/i, run.error_message)
    assert_match("nonexistent", run.error_message)
    assert_not_nil run.finished_at
    assert_equal 1, ScrapeRun.count
  end
end
