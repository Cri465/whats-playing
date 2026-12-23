require "test_helper"
require "rake"

class ScrapeTasksTest < ActiveSupport::TestCase
  include EmptyDatabase
  setup do
    Rails.application.load_tasks unless Rake::Task.task_defined?("scrape:all")
  end

  # Cinemas below are made through their chain: create_cinema builds a spare
  # chain, which would add a line to the output.
  def followed(cinema)
    UserCinema.create!(user: create_user, cinema: cinema)
    cinema
  end

  def run_task(name, *args)
    task = Rake::Task[name]
    task.reenable
    capture_io { task.invoke(*args) }.first
  end

  test "scrape:all prints a line per chain with its status and counts" do
    chain = create_chain(slug: "curzon")
    followed(chain.cinemas.create!(name: "soho", site_slug: "soho"))
    create_film(title: "Anora", year: 2024)
    output = run_task("scrape:all")
    assert_equal 1, output.lines.size
    assert_match(/\Acurzon: succeeded, 1 created, 0 updated, 1 skipped\z/, output.chomp)
    assert_equal 1, Showing.count
  end

  test "an unknown scraper is reported and the next chain still runs" do
    broken = create_chain(slug: "a-broken", scraper_key: "nope")
    followed(broken.cinemas.create!(name: "x", site_slug: "x"))
    chain = create_chain(slug: "curzon")
    followed(chain.cinemas.create!(name: "soho", site_slug: "soho"))
    create_film(title: "Anora", year: 2024)
    lines = run_task("scrape:all").lines.map(&:chomp)
    assert_equal 2, lines.size
    assert_match(/\Aa-broken: failed, 0 created, 0 updated, 0 skipped: Scrapers::UnknownScraper: No scraper registered for "nope"/, lines.first)
    assert_match(/\Acurzon: succeeded, 1 created/, lines.last)
  end

  test "inactive chains are not scraped" do
    create_chain(slug: "curzon", active: false)
    assert_equal "", run_task("scrape:all")
    assert_equal 0, ScrapeRun.count
  end

  test "scrape:due imports only due cinemas and prints a line per chain" do
    chain = create_chain(slug: "curzon")
    due = followed(chain.cinemas.create!(name: "soho", site_slug: "soho"))
    fresh = followed(chain.cinemas.create!(name: "mayfair", site_slug: "mayfair", last_scraped_at: 1.minute.ago))
    chain.cinemas.create!(name: "aldgate", site_slug: "aldgate")
    idle = create_chain(slug: "picturehouse")
    followed(idle.cinemas.create!(name: "ritzy", site_slug: "the-ritzy", last_scraped_at: 1.minute.ago))
    create_film(title: "Anora", year: 2024)
    create_film(title: "Dune: Part Two", year: 2024)
    create_film(title: "Vertigo", year: 1958)

    assert_no_changes -> { fresh.reload.last_scraped_at } do
      assert_equal "curzon: succeeded, 1 created, 0 updated, 1 skipped\n", run_task("scrape:due")
    end
    assert_equal [ due.id ], Showing.distinct.pluck(:cinema_id)
    assert_equal [ chain ], ScrapeRun.all.map(&:chain)
  end

  test "scrape:due prints nothing when nothing is due" do
    assert_equal "", run_task("scrape:due")
  end

  test "scrape:all imports only the named chains" do
    curzon = create_chain(slug: "curzon")
    followed(curzon.cinemas.create!(name: "soho", site_slug: "soho"))
    picturehouse = create_chain(slug: "picturehouse")
    followed(picturehouse.cinemas.create!(name: "ritzy", site_slug: "the-ritzy"))
    create_film(title: "Anora", year: 2024)

    output = run_task("scrape:all", "curzon")

    assert_equal 1, output.lines.size
    assert_match(/\Acurzon: succeeded/, output)
    assert_equal [ curzon ], ScrapeRun.all.map(&:chain)
  end

  test "scrape:due takes the same slugs" do
    curzon = create_chain(slug: "curzon")
    followed(curzon.cinemas.create!(name: "soho", site_slug: "soho"))
    picturehouse = create_chain(slug: "picturehouse")
    followed(picturehouse.cinemas.create!(name: "ritzy", site_slug: "the-ritzy"))
    create_film(title: "Anora", year: 2024)

    output = run_task("scrape:due", "picturehouse")

    assert_equal 1, output.lines.size
    assert_match(/\Apicturehouse: succeeded/, output)
  end

  test "an unknown slug aborts before any import" do
    chain = create_chain(slug: "curzon")
    followed(chain.cinemas.create!(name: "soho", site_slug: "soho"))

    %w[scrape:all scrape:due].each do |name|
      error = nil
      _, err = capture_io { error = assert_raises(SystemExit) { Rake::Task[name].tap(&:reenable).invoke("curzon", "nope") } }
      assert_equal 1, error.status
      assert_includes err, "Unknown chain nope. Known chains: curzon"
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
      vue = create_chain(slug: "vue", scraper_key: "vue")
      followed(vue.cinemas.create!(name: "Islington", site_slug: "10032"))
      odeon = create_chain(slug: "odeon", scraper_key: "odeon")
      followed(odeon.cinemas.create!(name: "Hull", site_slug: "440"))
      create_film(title: "Anora", year: 2024)

      lines = run_task("scrape:all").lines.map(&:chomp)

      assert_equal 2, lines.size
      assert_match(/\Avue: failed, .*vue is down/, lines.find { |l| l.start_with?("vue:") })
      assert_match(/\Aodeon: succeeded, 1 created/, lines.find { |l| l.start_with?("odeon:") })
    ensure
      originals.each { |slug, scraper| Scrapers::Registry.register(slug, scraper) }
    end
  end
end
