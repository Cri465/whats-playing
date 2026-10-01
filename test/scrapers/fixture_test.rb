require "test_helper"
require "socket"

class Scrapers::FixtureTest < ActiveSupport::TestCase
  setup do
    @root = Dir.mktmpdir
    @original_root = Scrapers::Fixture.fixture_root
    Scrapers::Fixture.fixture_root = Pathname.new(@root)
    @chain = create_chain(slug: "picturehouse")
    @cinema = create_cinema(chain: @chain, site_slug: "the-ritzy")
  end

  teardown do
    Scrapers::Fixture.fixture_root = @original_root
    FileUtils.remove_entry(@root)
  end

  def write_fixture(showings)
    File.write(File.join(@root, "picturehouse.json"), JSON.generate({ showings: showings }))
  end

  test "reads showings for the chain and returns value objects" do
    write_fixture([
      { cinema_site_slug: "the-ritzy", raw_title: "VERTIGO (1958) – 4K Restoration",
        starts_in_days: 2, time: "19:30", screen_name: "Screen 1",
        formats: [ "4K" ], booking_url: "https://example.test/book", external_id: "ph-1" }
    ])

    showings = Scrapers::Fixture.new(chain: @chain).fetch_showings([ @cinema ])

    assert_equal 1, showings.size
    data = showings.first
    assert_instance_of Scrapers::ShowingData, data
    assert_equal "the-ritzy", data.cinema_site_slug
    assert_equal "VERTIGO (1958) – 4K Restoration", data.raw_title
    assert_equal "Screen 1", data.screen_name
    assert_equal [ "4K" ], data.formats
    assert_equal "ph-1", data.external_id
  end

  test "resolves starts_in_days and time against today" do
    # Relative offsets, so committed fixtures never go stale.
    write_fixture([ { cinema_site_slug: "the-ritzy", raw_title: "Anora",
                      starts_in_days: 3, time: "20:15" } ])

    data = Scrapers::Fixture.new(chain: @chain).fetch_showings([ @cinema ]).first

    assert_equal Date.current + 3, data.starts_at.to_date
    assert_equal 20, data.starts_at.hour
    assert_equal 15, data.starts_at.min
  end

  test "accepts an absolute starts_at when a fixture gives one" do
    write_fixture([ { cinema_site_slug: "the-ritzy", raw_title: "Anora",
                      starts_at: "2026-10-03T19:30:00Z" } ])

    data = Scrapers::Fixture.new(chain: @chain).fetch_showings([ @cinema ]).first

    assert_equal Time.utc(2026, 10, 3, 19, 30), data.starts_at
  end

  test "defaults optional fields" do
    write_fixture([ { cinema_site_slug: "the-ritzy", raw_title: "Anora",
                      starts_in_days: 1, time: "18:00" } ])

    data = Scrapers::Fixture.new(chain: @chain).fetch_showings([ @cinema ]).first

    assert_equal "", data.screen_name
    assert_equal [], data.formats
    assert_nil data.booking_url
    assert_nil data.external_id
  end

  test "returns only showings for the cinemas it was given" do
    other = create_cinema(chain: @chain, name: "Clapham", site_slug: "clapham")
    write_fixture([
      { cinema_site_slug: "the-ritzy", raw_title: "Anora", starts_in_days: 1, time: "18:00" },
      { cinema_site_slug: "clapham", raw_title: "Anora", starts_in_days: 1, time: "20:00" }
    ])

    showings = Scrapers::Fixture.new(chain: @chain).fetch_showings([ other ])

    assert_equal [ "clapham" ], showings.map(&:cinema_site_slug)
  end

  test "returns an empty array when the chain has no fixture file" do
    chainless = create_chain(slug: "unknown-chain")

    assert_empty Scrapers::Fixture.new(chain: chainless).fetch_showings([ @cinema ])
  end

  test "raises a clear error for malformed JSON" do
    File.write(File.join(@root, "picturehouse.json"), "{ not json")

    assert_raises(JSON::ParserError) do
      Scrapers::Fixture.new(chain: @chain).fetch_showings([ @cinema ])
    end
  end

  test "makes no network calls" do
    write_fixture([ { cinema_site_slug: "the-ritzy", raw_title: "Anora",
                      starts_in_days: 1, time: "18:00" } ])

    # Phase 1 forbids network access outright, so prove it rather than assert
    # that we looked. Every HTTP client ultimately opens a TCP socket, so
    # refusing to open one catches any of them.
    attempts = []
    original = TCPSocket.method(:open)
    TCPSocket.define_singleton_method(:open) do |*args, **kwargs, &block|
      attempts << args
      original.call(*args, **kwargs, &block)
    end

    begin
      assert_equal 1, Scrapers::Fixture.new(chain: @chain).fetch_showings([ @cinema ]).size
    ensure
      TCPSocket.define_singleton_method(:open, original)
    end

    assert_empty attempts, "scraper opened a TCP socket"
  end
end
