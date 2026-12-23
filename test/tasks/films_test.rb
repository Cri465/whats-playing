require "test_helper"
require "rake"

class FilmsTasksTest < ActiveSupport::TestCase
  include EmptyDatabase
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
    first = create_film(title: "Alien", year: 1979)
    second = create_film(title: "Heat", year: 1995)
    create_film(title: "Hamlet", year: 1996, tmdb_id: "10549")
    clear_enqueued_jobs

    assert_equal "Queued 2 films for TMDB lookup\n", run_task("films:verify_all")
    ids = enqueued_jobs.select { _1["job_class"] == "Films::VerifyJob" }.map { _1["arguments"].first["_aj_globalid"].split("/").last.to_i }
    assert_equal [ first.id, second.id ].sort, ids.sort
  end

  test "films:verify_all says film for one" do
    create_film(title: "Alien", year: 1979)
    assert_equal "Queued 1 film for TMDB lookup\n", run_task("films:verify_all")
  end
end
