require "test_helper"
require "rake"

class ScrapeTasksTest < ActiveSupport::TestCase
  setup do
    Rails.application.load_tasks unless Rake::Task.task_defined?("scrape:all")
  end

  # Cinemas below are made through their chain: create_cinema builds a spare
  # chain, which would add a line to the output.
  def followed(cinema)
    UserCinema.create!(user: create_user, cinema: cinema)
    cinema
  end

  def run_task(name)
    task = Rake::Task[name]
    task.reenable
    capture_io { task.invoke }.first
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

  test "scrape:due lists each due cinema as chain/site_slug" do
    user = create_user
    chain = create_chain(slug: "curzon")
    due = chain.cinemas.create!(name: "soho", site_slug: "soho")
    fresh = chain.cinemas.create!(name: "mayfair", site_slug: "mayfair", last_scraped_at: 1.minute.ago)
    chain.cinemas.create!(name: "aldgate", site_slug: "aldgate")
    [ due, fresh ].each { |cinema| UserCinema.create!(user: user, cinema: cinema) }
    assert_equal "curzon/soho\n", run_task("scrape:due")
  end

  test "scrape:due prints nothing when nothing is due" do
    assert_equal "", run_task("scrape:due")
  end
end
