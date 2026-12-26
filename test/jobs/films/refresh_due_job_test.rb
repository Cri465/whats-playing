require "test_helper"

class Films::RefreshDueJobTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  def run_job(client = FakeTmdb.new)
    clear_enqueued_jobs
    with_tmdb(client) { Films::RefreshDueJob.perform_now }
    enqueued_jobs.select { _1["job_class"] == "Films::RefreshDetailsJob" }
      .map { _1["arguments"].first["_aj_globalid"].split("/").last.to_i }
  end

  test "runs on the within_1_day queue" do
    assert_equal "within_1_day", Films::RefreshDueJob.queue_name
  end

  test "queues a verified film never checked" do
    assert_nil films(:hamlet).tmdb_checked_at
    assert_equal [ films(:hamlet).id ], run_job
  end

  test "queues a verified film checked over 30 days ago" do
    films(:hamlet).update!(tmdb_checked_at: 31.days.ago)
    assert_equal [ films(:hamlet).id ], run_job
  end

  test "skips a verified film checked within 30 days" do
    films(:hamlet).update!(tmdb_checked_at: 29.days.ago)
    assert_empty run_job
  end

  test "never queues an unverified film" do
    films(:hamlet).update!(tmdb_checked_at: 1.day.ago)
    films(:vertigo).update!(tmdb_checked_at: 31.days.ago) # and Alien was never checked
    assert_empty run_job
  end

  test "queues nothing without a token" do
    assert_not Tmdb.configured?
    assert_empty run_job(nil)
  end
end
