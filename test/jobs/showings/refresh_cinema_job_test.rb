require "test_helper"

class Showings::RefreshCinemaJobTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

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

  private

  def record_imports
    calls = []
    original = Showings::Importer.method(:call)
    Showings::Importer.define_singleton_method(:call) { |**kwargs| calls << kwargs }
    yield
    calls
  ensure
    Showings::Importer.define_singleton_method(:call, original)
  end
end
