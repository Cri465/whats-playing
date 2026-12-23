require "test_helper"

class Showings::QueueRefreshTest < ActiveSupport::TestCase
  include EmptyDatabase
  include ActiveJob::TestHelper

  test "queues stale cinemas and stamps them" do
    cinema = create_cinema(site_slug: "a")
    freeze_time do
      assert_enqueued_with(job: Showings::RefreshCinemaJob, args: [ cinema ], queue: "within_5_minutes") do
        assert_equal [ cinema ], Showings::QueueRefresh.call([ cinema ], queue: "within_5_minutes")
      end
      assert_equal Time.current, cinema.reload.refresh_attempted_at
    end
  end

  test "skips cinemas attempted within the window" do
    fresh = create_cinema(site_slug: "a", refresh_attempted_at: 1.minute.ago)
    scraped = create_cinema(site_slug: "b", last_scraped_at: 1.minute.ago)
    assert_no_enqueued_jobs do
      assert_empty Showings::QueueRefresh.call([ fresh, scraped ], queue: "within_5_seconds")
    end
  end

  test "keeps the given order" do
    a = create_cinema(site_slug: "a")
    b = create_cinema(site_slug: "b")
    c = create_cinema(site_slug: "c")
    assert_equal [ c, a, b ], Showings::QueueRefresh.call([ c, a, b ], queue: "within_5_seconds")
    queued_ids = enqueued_jobs.map { |job| job["arguments"].first["_aj_globalid"][/\d+\z/].to_i }
    assert_equal [ c.id, a.id, b.id ], queued_ids
  end
end
