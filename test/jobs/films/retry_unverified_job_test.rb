require "test_helper"

class Films::RetryUnverifiedJobTest < ActiveSupport::TestCase
  include EmptyDatabase
  include ActiveJob::TestHelper

  test "runs on the within_1_day queue" do
    assert_equal "within_1_day", Films::RetryUnverifiedJob.queue_name
  end

  def run_job(client = FakeTmdb.new)
    clear_enqueued_jobs
    with_tmdb(client) { Films::RetryUnverifiedJob.perform_now }
    enqueued_jobs.select { _1["job_class"] == "Films::VerifyJob" }.size
  end

  def queued_film_ids
    enqueued_jobs.select { _1["job_class"] == "Films::VerifyJob" }.map { _1["arguments"].first["_aj_globalid"].split("/").last.to_i }
  end

  test "queues films never checked and films checked over a day ago" do
    never = create_film(title: "Alien", year: 1979)
    stale = create_film(title: "Heat", year: 1995, tmdb_checked_at: 25.hours.ago)
    run_job
    assert_equal [ never.id, stale.id ].sort, queued_film_ids.sort
  end

  test "skips films checked recently, verified films and films with pending candidates" do
    create_film(title: "Alien", year: 1979, tmdb_checked_at: 1.hour.ago)
    create_film(title: "Hamlet", year: 1996, tmdb_id: "10549")
    waiting = create_film(title: "Heat", year: 1995)
    waiting.candidates.create!(tmdb_id: "1", title: "Heat")
    assert_equal 0, run_job
  end

  test "queues a film whose candidates were all rejected" do
    film = create_film(title: "Heat", year: 1995)
    film.candidates.create!(tmdb_id: "1", title: "Heat", status: "rejected")
    run_job
    assert_equal [ film.id ], queued_film_ids
  end

  test "queues nothing without a token" do
    create_film(title: "Alien", year: 1979)
    assert_not Tmdb.configured?
    assert_equal 0, run_job(nil)
  end
end
