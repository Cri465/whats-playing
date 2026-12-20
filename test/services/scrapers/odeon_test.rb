require "test_helper"

class ScrapersOdeonTest < ActiveSupport::TestCase
  Perf = Struct.new(:cinema_id, :title, :film_name, :film_year, :starting_at, :film_starting_at, :screen_name,
                    :booking_url, :showtime_id, :dimension, :variant, :film_id, :moviexchange_id,
                    :release_date, :runtime_minutes, :certificate, :synopsis, keyword_init: true)

  class FakePerformances
    attr_reader :calls

    def initialize(rows = [], error: nil)
      @rows = rows
      @error = error
      @calls = []
    end

    def at(cinema_id, from:, to:)
      raise @error if @error

      @calls << [ cinema_id, from, to ]
      @rows.fetch(cinema_id, [])
    end
  end

  FakeCinema = Struct.new(:id) do
    def url = "https://www.odeon.co.uk/cinemas/#{id}"
  end

  setup do
    @chain = create_chain(slug: "odeon", scraper_key: "odeon", base_url: "https://www.odeon.co.uk")
    @hull = create_cinema(chain: @chain, site_slug: "440")
    @from = Date.new(2026, 12, 21)
    @to = Date.new(2026, 12, 22)
    @tokens = 0
  end

  def perf(**attrs)
    Perf.new({ cinema_id: "440", title: "Wicked: For Good - IMAX", film_name: "Wicked: For Good", film_year: nil,
               starting_at: Time.utc(2026, 12, 21, 18, 30), film_starting_at: Time.utc(2026, 12, 21, 18, 40),
               screen_name: "Screen 3", booking_url: "https://www.odeon.co.uk/book/1", showtime_id: "1",
               dimension: "2d", variant: [], film_id: "HO1", moviexchange_id: "mx-1",
               release_date: Date.new(2026, 12, 18), runtime_minutes: 150, certificate: "12A",
               synopsis: "Green." }.merge(attrs))
  end

  def scraper(rows = {}, error: nil)
    @performances = FakePerformances.new(rows, error: error)
    Scrapers::Odeon.new(chain: @chain, performances: @performances, cinemas: FakeCinema, token: -> { @tokens += 1 })
  end

  def fetch(rows = {}, cinemas: [ @hull ])
    scraper(rows).fetch_showings(cinemas, from: @from, to: @to)
  end

  test "is registered as odeon" do
    assert_equal Scrapers::Odeon, Scrapers::Registry.scrapers["odeon"]
  end

  test "maps a performance to showing data with its film data" do
    row = perf(film_year: 2025, variant: %w[imax isense], dimension: "3d")
    data = fetch({ "440" => [ row ] }).sole

    assert_equal "440", data.cinema_site_slug
    assert_equal "Wicked: For Good - IMAX", data.raw_title
    assert_equal Time.utc(2026, 12, 21, 18, 30), data.starts_at
    assert_equal Time.utc(2026, 12, 21, 18, 40), data.film_starts_at
    assert_equal "Screen 3", data.screen_name
    assert_equal "https://www.odeon.co.uk/book/1", data.booking_url
    assert_equal "1", data.external_id
    assert_equal [ "IMAX", "iSense", "3D" ], data.formats
    assert_equal Scrapers::FilmData.new(title: "Wicked: For Good", year: 2025, release_date: Date.new(2026, 12, 18),
                                        runtime_minutes: 150, certificate: "12A", synopsis: "Green.",
                                        identifiers: { "odeon" => "HO1", "moviexchange" => "mx-1" }), data.film
  end

  test "the showing's cinema is the one fetched, whatever the performance's cinema id" do
    data = fetch({ "440" => [ perf(cinema_id: "0440") ] }).sole

    assert_equal "440", data.cinema_site_slug
  end

  test "a missing screen name is blank" do
    assert_equal "", fetch({ "440" => [ perf(screen_name: nil) ] }).sole.screen_name
  end

  test "asks for each cinema from the day before to the last day" do
    other = create_cinema(chain: @chain, site_slug: "441")
    fetch({}, cinemas: [ @hull, other ])

    assert_equal [ [ "440", @from - 1, @to ], [ "441", @from - 1, @to ] ], @performances.calls
  end

  test "keeps an after-midnight showing on the first day and drops the day before's evening" do
    evening = perf(showtime_id: "eve", starting_at: Time.utc(2026, 12, 20, 20, 0))
    after_midnight = perf(showtime_id: "late", starting_at: Time.utc(2026, 12, 21, 0, 30))
    last = perf(showtime_id: "last", starting_at: Time.utc(2026, 12, 22, 23, 0))
    beyond = perf(showtime_id: "beyond", starting_at: Time.utc(2026, 12, 23, 0, 30))

    ids = fetch({ "440" => [ evening, after_midnight, last, beyond ] }).map(&:external_id)

    assert_equal %w[late last], ids
  end

  test "London summer time dates decide the range" do
    late = perf(showtime_id: "late", starting_at: Time.utc(2026, 6, 30, 23, 30))
    after = perf(showtime_id: "after", starting_at: Time.utc(2026, 7, 1, 23, 30))

    ids = scraper({ "440" => [ late, after ] }).fetch_showings([ @hull ], from: Date.new(2026, 7, 1), to: Date.new(2026, 7, 1)).map(&:external_id)

    assert_equal %w[late], ids
  end

  test "unknown variants such as audio described and kids are not formats" do
    row = perf(variant: %w[audio_described kids senior arts subtitled autism_friendly baby])

    assert_equal [ "subtitled", "relaxed screening", "parent & baby" ], fetch({ "440" => [ row ] }).sole.formats
  end

  test "a repeated format is not repeated" do
    assert_equal [ "IMAX" ], fetch({ "440" => [ perf(variant: %w[imax imax]) ] }).sole.formats
  end

  test "a missing moviexchange id is left out of identifiers" do
    data = fetch({ "440" => [ perf(moviexchange_id: nil) ] }).sole

    assert_equal({ "odeon" => "HO1" }, data.film.identifiers)
  end

  test "ensures the token once per fetch" do
    other = create_cinema(chain: @chain, site_slug: "441")
    fetch({}, cinemas: [ @hull, other ])

    assert_equal 1, @tokens
  end

  test "no cinemas means no token and no rows" do
    assert_equal [], fetch({}, cinemas: [])
    assert_equal 0, @tokens
  end

  test "an error from the gem propagates" do
    s = scraper({}, error: RuntimeError.new("boom"))

    assert_raises(RuntimeError) { s.fetch_showings([ @hull ], from: @from, to: @to) }
  end

  test "listings_url uses the stored url, else the gem's" do
    @hull.listings_url = "https://stored.example/hull"
    assert_equal "https://stored.example/hull", scraper.listings_url(@hull)

    @hull.listings_url = nil
    assert_equal "https://www.odeon.co.uk/cinemas/440", scraper.listings_url(@hull)
  end
end
