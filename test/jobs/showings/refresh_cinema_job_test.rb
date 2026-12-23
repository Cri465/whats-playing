require "test_helper"

class Showings::RefreshCinemaJobTest < ActiveSupport::TestCase
  include EmptyDatabase
  include ActiveJob::TestHelper

  teardown { @failing_keys&.each { |key| Scrapers::Registry.scrapers.delete(key) } }

  test "runs on the within_5_seconds queue" do
    assert_equal "within_5_seconds", Showings::RefreshCinemaJob.queue_name
  end

  test "imports only that cinema" do
    cinema = create_cinema(site_slug: "a")
    create_cinema(chain: cinema.chain, site_slug: "b")
    calls = record_imports { Showings::RefreshCinemaJob.perform_now(cinema) }
    assert_equal [ { chain: cinema.chain, cinemas: [ cinema ] } ], calls
  end

  test "skips a cinema scraped within the window" do
    cinema = create_cinema(site_slug: "a", last_scraped_at: 1.minute.ago)
    assert_empty record_imports { Showings::RefreshCinemaJob.perform_now(cinema) }
  end

  test "force imports even when scraped within the window" do
    cinema = create_cinema(site_slug: "a", last_scraped_at: 1.minute.ago)
    assert_equal 1, record_imports { Showings::RefreshCinemaJob.perform_now(cinema, force: true) }.size
  end

  test "does not skip because of refresh_attempted_at" do
    cinema = create_cinema(site_slug: "a", refresh_attempted_at: 1.minute.ago)
    assert_equal 1, record_imports { Showings::RefreshCinemaJob.perform_now(cinema) }.size
  end

  test "the concurrency key is the cinema" do
    a = create_cinema(site_slug: "a")
    b = create_cinema(chain: a.chain, site_slug: "b")
    key = ->(cinema, **kwargs) { Showings::RefreshCinemaJob.new(cinema, **kwargs).concurrency_key }
    assert_equal key.(a), key.(a, force: true)
    assert_not_equal key.(a), key.(b)
  end

  test "discards a job whose cinema is gone" do
    cinema = create_cinema(site_slug: "a")
    Showings::RefreshCinemaJob.perform_later(cinema)
    cinema.destroy!
    assert_nothing_raised { perform_enqueued_jobs }
  end

  test "a temporary failure is retried on the same queue, up to three attempts" do
    [ Net::ReadTimeout.new, RuntimeError.new("Vista HTTP error 503"), RuntimeError.new("HTTP error 429 from example.com"),
      ActiveRecord::Deadlocked.new("deadlock") ].each do |error|
      cinema = failing_cinema(error)
      assert_difference -> { cinema.chain.scrape_runs.where(status: "failed").count }, 3, error.inspect do
        perform_enqueued_jobs(queue: "within_1_hour") { cinema.refresh(queue: "within_1_hour", force: true) }
      end
    end
  end

  test "any other failure is not retried" do
    [ RuntimeError.new("Vista HTTP error 403"), KeyError.new("key not found") ].each do |error|
      cinema = failing_cinema(error)
      assert_difference -> { cinema.chain.scrape_runs.where(status: "failed").count }, 1, error.inspect do
        perform_enqueued_jobs { cinema.refresh(force: true) }
      end
    end
  end

  test "a failed import is logged with its cinema and error" do
    cinema = failing_cinema(KeyError.new("no sites"))
    log = capture_log { Showings::RefreshCinemaJob.perform_now(cinema) }
    assert_includes log, "Refreshing #{cinema.name} failed: KeyError: no sites"
  end

  private

  # A followed cinema whose chain's scraper raises the error.
  def failing_cinema(error)
    key = "failing-#{next_builder_number}"
    Scrapers::Registry.register(key, Class.new(Scrapers::Base) { define_method(:fetch_showings) { |*, **| raise error } })
    (@failing_keys ||= []) << key
    create_cinema(chain: create_chain(scraper_key: key), site_slug: "a").tap { |cinema| create_user.follow(cinema) }
  end

  def capture_log
    output = StringIO.new
    logger = ActiveSupport::Logger.new(output)
    Rails.logger.broadcast_to(logger)
    yield
    output.string
  ensure
    Rails.logger.stop_broadcasting_to(logger)
  end

  def record_imports
    calls = []
    original = Showings::Importer.method(:call)
    Showings::Importer.define_singleton_method(:call) do |**kwargs|
      calls << kwargs
      ScrapeRun.new(status: "succeeded")
    end
    yield
    calls
  ensure
    Showings::Importer.define_singleton_method(:call, original)
  end
end
