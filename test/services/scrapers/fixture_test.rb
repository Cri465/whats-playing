require "test_helper"
require "tmpdir"
require "socket"

class ScrapersFixtureTest < ActiveSupport::TestCase
  setup do
    @root = Pathname(Dir.mktmpdir)
    @chain = create_chain(slug: "demo", base_url: "https://demo.example.com")
    @soho = create_cinema(chain: @chain, site_slug: "soho")
    @mayfair = create_cinema(chain: @chain, site_slug: "mayfair")
  end

  teardown { FileUtils.remove_entry(@root) }

  def write_fixture(rows, name: "demo")
    @root.join("#{name}.json").write(JSON.generate({ showings: rows }))
  end

  def scraper = Scrapers::Fixture.new(chain: @chain, root: @root)

  test "is registered as fixture" do
    assert_equal Scrapers::Fixture, Scrapers::Registry.scrapers["fixture"]
  end

  test "rows become ShowingData" do
    write_fixture([ { cinema_site_slug: "soho", raw_title: "Anora", starts_in_days: 1, time: "18:30",
                      screen_name: "Screen 1", formats: [ "IMAX" ], booking_url: "https://x.example/1", external_id: "a1" } ])
    data = scraper.fetch_showings([ @soho ]).sole
    assert_instance_of Scrapers::ShowingData, data
    assert_equal "soho", data.cinema_site_slug
    assert_equal "Anora", data.raw_title
    assert_equal "Screen 1", data.screen_name
    assert_equal [ "IMAX" ], data.formats
    assert_equal "https://x.example/1", data.booking_url
    assert_equal "a1", data.external_id
  end

  test "omitted optional fields take the defaults" do
    write_fixture([ { cinema_site_slug: "soho", raw_title: "Anora", starts_in_days: 1, time: "18:30" } ])
    data = scraper.fetch_showings([ @soho ]).sole
    assert_equal "", data.screen_name
    assert_equal [], data.formats
    assert_nil data.booking_url
  end

  test "starts_in_days and time give that time in London, in days from today" do
    write_fixture([ { cinema_site_slug: "soho", raw_title: "Anora", starts_in_days: 2, time: "19:30" } ])
    travel_to Time.utc(2026, 7, 1, 23, 30) do # 00:30 on 2 July in London
      starts_at = scraper.fetch_showings([ @soho ]).sole.starts_at
      assert_equal Time.find_zone("London").local(2026, 7, 4, 19, 30), starts_at
      assert_equal Time.utc(2026, 7, 4, 18, 30), starts_at.utc
    end
  end

  test "an absolute starts_at works" do
    write_fixture([ { cinema_site_slug: "soho", raw_title: "Anora", starts_at: "2026-12-25T14:00:00Z" } ])
    assert_equal Time.utc(2026, 12, 25, 14), scraper.fetch_showings([ @soho ]).sole.starts_at
  end

  test "only requested cinemas are returned" do
    write_fixture([ { cinema_site_slug: "soho", raw_title: "A", starts_in_days: 1, time: "18:00" },
                    { cinema_site_slug: "mayfair", raw_title: "B", starts_in_days: 1, time: "18:00" } ])
    assert_equal [ "A" ], scraper.fetch_showings([ @soho ]).map(&:raw_title)
    assert_equal %w[A B], scraper.fetch_showings([ @soho, @mayfair ]).map(&:raw_title)
  end

  test "a missing file raises" do
    assert_raises(Errno::ENOENT) { scraper.fetch_showings([ @soho ]) }
  end

  test "bad JSON raises" do
    @root.join("demo.json").write("{ nope")
    assert_raises(JSON::ParserError) { scraper.fetch_showings([ @soho ]) }
  end

  test "listings_url is built from base_url and site_slug" do
    assert_equal "https://demo.example.com/cinema/soho/whats-on", scraper.listings_url(@soho)
  end

  test "fetching opens no sockets" do
    write_fixture([ { cinema_site_slug: "soho", raw_title: "A", starts_in_days: 1, time: "18:00" } ])
    opened = []
    original = TCPSocket.method(:open)
    TCPSocket.define_singleton_method(:open) { |*args, **| opened << args }
    begin
      scraper.fetch_showings([ @soho ])
    ensure
      TCPSocket.define_singleton_method(:open, original)
    end
    assert_empty opened
  end
end
