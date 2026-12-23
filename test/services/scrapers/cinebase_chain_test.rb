require "test_helper"

class ScrapersCinebaseChainTest < ActiveSupport::TestCase
  include EmptyDatabase
  Perf = Struct.new(:cinema_id, :title, :film_name, :film_year, :starting_at, :film_starting_at, :screen_name,
                    :booking_url, :showtime_id, :dimension, :variant, :film_id, :moviexchange_id,
                    :release_date, :runtime_minutes, :certificate, :synopsis, :premium_screen?, keyword_init: true)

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
    @gem = fake_gem("odeon", "odeon")
    @hull = create_cinema(chain: @chain, site_slug: "440")
    @from = Date.new(2026, 12, 21)
    @to = Date.new(2026, 12, 22)
    @tokens = 0
  end

  def fake_gem(slug, scheme, token: true)
    ChainGem.new(slug: slug, name: slug, base_url: "https://#{slug}.example", namespace: Module.new, film_scheme: scheme,
                 token: token ? -> { @tokens += 1 } : -> { }, cinema_name: ->(cinema) { cinema.name })
  end

  def perf(**attrs)
    Perf.new({ cinema_id: "440", title: "Wicked: For Good - IMAX", film_name: "Wicked: For Good", film_year: nil,
               starting_at: Time.utc(2026, 12, 21, 18, 30), film_starting_at: Time.utc(2026, 12, 21, 18, 40),
               screen_name: "Screen 3", booking_url: "https://www.odeon.co.uk/book/1", showtime_id: "1",
               dimension: "2d", variant: [], film_id: "HO1", moviexchange_id: "mx-1",
               release_date: Date.new(2026, 12, 18), runtime_minutes: 150, certificate: "12A",
               synopsis: "Green.", premium_screen?: false }.merge(attrs))
  end

  def scraper(rows = {}, error: nil, chain: @chain, gem: @gem)
    @performances = FakePerformances.new(rows, error: error)
    Scrapers::CinebaseChain.new(chain: chain, gem: gem, performances: @performances, cinemas: FakeCinema)
  end

  def fetch(rows = {}, cinemas: [ @hull ])
    scraper(rows).fetch_showings(cinemas, from: @from, to: @to)
  end

  test "is registered as odeon" do
    assert_equal Scrapers::CinebaseChain, Scrapers::Registry.scrapers["odeon"]
  end

  test "every chain is registered" do
    ChainGems.all.each do |chain|
      assert_equal Scrapers::CinebaseChain, Scrapers::Registry.scrapers[chain.slug], chain.slug
    end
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

  test "carries whether the screen is premium" do
    assert_equal true, fetch({ "440" => [ perf(premium_screen?: true) ] }).sole.premium_screen
    assert_equal false, fetch({ "440" => [ perf(premium_screen?: false) ] }).sole.premium_screen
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

  test "uses the chain's own film scheme first" do
    vue = create_chain(slug: "vue", scraper_key: "vue", base_url: "https://www.myvue.com")
    cinema = create_cinema(chain: vue, site_slug: "10032")
    data = scraper({ "10032" => [ perf(film_id: "v1") ] }, chain: vue, gem: fake_gem("vue", "vue"))
           .fetch_showings([ cinema ], from: @from, to: @to).sole

    assert_equal %w[vue moviexchange], data.film.identifiers.keys
  end

  test "Everyman and Showcase share the boxoffice scheme" do
    everyman = create_chain(slug: "everyman", scraper_key: "everyman", base_url: "https://www.everymancinema.com")
    cinema = create_cinema(chain: everyman, site_slug: "x1")
    data = scraper({ "x1" => [ perf(film_id: "45156", moviexchange_id: nil) ] }, chain: everyman, gem: fake_gem("everyman", "boxoffice"))
           .fetch_showings([ cinema ], from: @from, to: @to).sole

    assert_equal({ "boxoffice" => "45156" }, data.film.identifiers)
  end

  test "maps every chain's format spellings" do
    formats = ->(*variants) { fetch({ "440" => [ perf(variant: variants) ] }).sole.formats }

    assert_equal [ "subtitled" ], formats.call("subbed", "subtitled")
    assert_equal [ "relaxed screening" ], formats.call("autism-friendly", "relaxed")
    assert_equal [ "4DX" ], formats.call("4dx")
    assert_equal [ "ScreenX", "XPlus", "35mm" ], formats.call("screenx", "xplus", "35mm")
    assert_equal [ "Dolby", "XL", "EPIC", "Superscreen" ], formats.call("dolby", "xl", "epic", "superscreen")
    assert_equal [ "70mm" ], formats.call("70mm")
    assert_equal [], formats.call("arts", "infinity_vision")
  end

  test "calls the chain's token step once per fetch" do
    cineworld = create_chain(slug: "cineworld", scraper_key: "cineworld", base_url: "https://www.cineworld.co.uk")
    cinemas = [ create_cinema(chain: cineworld, site_slug: "c1"), create_cinema(chain: cineworld, site_slug: "c2") ]
    scraper({}, chain: cineworld, gem: fake_gem("cineworld", "cineworld")).fetch_showings(cinemas, from: @from, to: @to)

    assert_equal 1, @tokens
  end

  test "has no token step for Vue" do
    vue = create_chain(slug: "vue", scraper_key: "vue", base_url: "https://www.myvue.com")
    cinema = create_cinema(chain: vue, site_slug: "10032")
    scraper({}, chain: vue, gem: fake_gem("vue", "vue", token: false)).fetch_showings([ cinema ], from: @from, to: @to)

    assert_equal 0, @tokens
  end

  test "defaults its gem and gem classes from the chain's scraper key" do
    vue = create_chain(slug: "vue", scraper_key: "vue", base_url: "https://www.myvue.com")
    s = Scrapers::CinebaseChain.new(chain: vue)

    assert_equal ChainGems.fetch("vue"), s.instance_variable_get(:@gem)
    assert_equal VueUk::Performance, s.instance_variable_get(:@performances)
  end
end
