require "test_helper"
require "rake"

class ScrapeTasksTest < ActiveSupport::TestCase
  setup do
    Rails.application.load_tasks unless Rake::Task.task_defined?("scrape:all")
    # Leaves Curzon, which reads a file: a followed cinema and a film it lists.
    chains(:odeon, :vue).each { |chain| chain.update!(active: false) }
    followed(cinemas(:curzon_soho))
    Film.create!(title: "Anora", year: 2024)
  end

  def picturehouse
    @picturehouse ||= Chain.create!(name: "Picturehouse", slug: "picturehouse", scraper_key: "fixture", base_url: "https://www.picturehouses.com")
  end

  def followed(cinema)
    UserCinema.create!(user: users(:jo), cinema: cinema)
    cinema
  end

  def run_task(name, *args)
    task = Rake::Task[name]
    task.reenable
    capture_io { task.invoke(*args) }.first
  end

  test "scrape:all prints a line per chain with its status and counts" do
    output = run_task("scrape:all")
    assert_equal 1, output.lines.size
    assert_match(/\Acurzon: succeeded, 1 created, 0 updated, 1 skipped\z/, output.chomp)
    assert_equal 1, cinemas(:curzon_soho).showings.count
  end

  test "an unknown scraper is reported and the next chain still runs" do
    broken = Chain.create!(name: "Broken", slug: "a-broken", scraper_key: "nope", base_url: "https://broken.example.com")
    followed(broken.cinemas.create!(name: "x", site_slug: "x"))
    lines = run_task("scrape:all").lines.map(&:chomp)
    assert_equal 2, lines.size
    assert_match(/\Aa-broken: failed, 0 created, 0 updated, 0 skipped: Scrapers::UnknownScraper: No scraper registered for "nope"/, lines.first)
    assert_match(/\Acurzon: succeeded, 1 created/, lines.last)
  end

  test "inactive chains are not scraped" do
    chains(:curzon).update!(active: false)
    assert_equal "", run_task("scrape:all")
    assert_equal 0, ScrapeRun.count
  end

  test "scrape:due imports only due cinemas and prints a line per chain" do
    chain, due = chains(:curzon), cinemas(:curzon_soho)
    fresh = followed(chain.cinemas.create!(name: "mayfair", site_slug: "mayfair", last_scraped_at: 1.minute.ago))
    chain.cinemas.create!(name: "aldgate", site_slug: "aldgate")
    followed(picturehouse.cinemas.create!(name: "ritzy", site_slug: "the-ritzy", last_scraped_at: 1.minute.ago))
    Film.create!(title: "Dune: Part Two", year: 2024)

    before = Showing.ids
    assert_no_changes -> { fresh.reload.last_scraped_at } do
      assert_equal "curzon: succeeded, 1 created, 0 updated, 1 skipped\n", run_task("scrape:due")
    end
    assert_equal [ due.id ], Showing.where.not(id: before).distinct.pluck(:cinema_id)
    assert_equal [ chain ], ScrapeRun.all.map(&:chain)
  end

  test "scrape:due prints nothing when nothing is due" do
    cinemas(:curzon_soho).update!(last_scraped_at: 1.minute.ago)
    assert_equal "", run_task("scrape:due")
  end

  test "scrape:all imports only the named chains" do
    followed(picturehouse.cinemas.create!(name: "ritzy", site_slug: "the-ritzy"))

    output = run_task("scrape:all", "curzon")

    assert_equal 1, output.lines.size
    assert_match(/\Acurzon: succeeded/, output)
    assert_equal [ chains(:curzon) ], ScrapeRun.all.map(&:chain)
  end

  test "scrape:due takes the same slugs" do
    followed(picturehouse.cinemas.create!(name: "ritzy", site_slug: "the-ritzy"))

    output = run_task("scrape:due", "picturehouse")

    assert_equal 1, output.lines.size
    assert_match(/\Apicturehouse: succeeded/, output)
  end

  test "an unknown slug aborts before any import" do
    %w[scrape:all scrape:due].each do |name|
      error = nil
      _, err = capture_io { error = assert_raises(SystemExit) { Rake::Task[name].tap(&:reenable).invoke("curzon", "nope") } }
      assert_equal 1, error.status
      assert_includes err, "Unknown chain nope. Known chains: curzon, odeon, vue"
    end
    assert_equal 0, ScrapeRun.count
  end

  class RaisingScraper < Scrapers::Base
    def fetch_showings(_cinemas, from:, to:) = raise("vue is down")
    def listings_url(_cinema) = nil
  end

  class OneRowScraper < Scrapers::Base
    def fetch_showings(cinemas, from:, to:)
      [ Scrapers::ShowingData.new(cinema_site_slug: cinemas.first.site_slug, raw_title: "Anora", starts_at: from.in_time_zone.change(hour: 18),
                                  film_starts_at: nil, screen_name: "1", formats: [], booking_url: nil, external_id: "1",
                                  film: Scrapers::FilmData.new(title: "Anora", year: 2024, identifiers: {})) ]
    end

    def listings_url(_cinema) = nil
  end

  test "one chain failing doesn't stop the others" do
    originals = %w[vue odeon].to_h { |slug| [ slug, Scrapers::Registry.scrapers[slug] ] }
    begin
      Scrapers::Registry.register("vue", RaisingScraper)
      Scrapers::Registry.register("odeon", OneRowScraper)
      chains(:odeon, :vue).each { |chain| chain.update!(active: true) }
      chains(:curzon).update!(active: false)
      followed(cinemas(:vue_leeds)) # Sam already follows ODEON Hull

      lines = run_task("scrape:all").lines.map(&:chomp)

      assert_equal 2, lines.size
      assert_match(/\Avue: failed, .*vue is down/, lines.find { |l| l.start_with?("vue:") })
      assert_match(/\Aodeon: succeeded, 1 created/, lines.find { |l| l.start_with?("odeon:") })
    ensure
      originals.each { |slug, scraper| Scrapers::Registry.register(slug, scraper) }
    end
  end
end
