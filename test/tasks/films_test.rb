require "test_helper"
require "rake"

class FilmsTasksTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup do
    Rails.application.load_tasks unless Rake::Task.task_defined?("films:verify_all")
  end

  def run_task(name)
    task = Rake::Task[name]
    task.reenable
    capture_io { task.invoke }.first
  end

  test "films:verify_all queues every unverified film and says how many" do
    assert films(:hamlet).verified? # so it's left out
    assert_equal "Queued 2 films for TMDB lookup\n", run_task("films:verify_all")
    ids = enqueued_jobs.select { _1["job_class"] == "Films::VerifyJob" }.map { _1["arguments"].first["_aj_globalid"].split("/").last.to_i }
    assert_equal films(:alien, :vertigo).map(&:id).sort, ids.sort
  end

  test "films:verify_all says film for one" do
    films(:vertigo).update!(tmdb_id: "426") # leaves Alien
    assert_equal "Queued 1 film for TMDB lookup\n", run_task("films:verify_all")
  end

  test "films:refresh_all queues every verified film, however lately checked, and says how many" do
    films(:hamlet).update!(tmdb_checked_at: 1.hour.ago)
    films(:vertigo).update!(tmdb_id: "426")
    assert_equal "Queued 2 films for a TMDB refresh\n", run_task("films:refresh_all")
    ids = enqueued_jobs.select { _1["job_class"] == "Films::RefreshDetailsJob" }.map { _1["arguments"].first["_aj_globalid"].split("/").last.to_i }
    assert_equal films(:hamlet, :vertigo).map(&:id).sort, ids.sort
  end

  test "films:refresh_all says film for one" do
    assert_equal "Queued 1 film for a TMDB refresh\n", run_task("films:refresh_all")
  end
end
