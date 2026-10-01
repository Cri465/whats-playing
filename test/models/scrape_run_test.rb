require "test_helper"

class ScrapeRunTest < ActiveSupport::TestCase
  test "requires a chain and a known status" do
    run = ScrapeRun.new

    assert_not run.valid?
    assert_includes run.errors.attribute_names, :chain

    run.chain = create_chain
    run.status = "bananas"
    assert_not run.valid?
    assert_includes run.errors.attribute_names, :status
  end

  test "counters default to zero" do
    run = create_scrape_run

    assert_equal 0, run.showings_created
    assert_equal 0, run.showings_updated
    assert_equal 0, run.showings_skipped
  end

  test "status scopes partition runs" do
    ok = create_scrape_run(status: "succeeded")
    bad = create_scrape_run(status: "failed", error_message: "boom")
    running = create_scrape_run(status: "running")

    assert_equal [ ok ], ScrapeRun.succeeded.to_a
    assert_equal [ bad ], ScrapeRun.failed.to_a
    assert_includes ScrapeRun.all, running
  end

  test "duration_seconds is nil until the run finishes" do
    run = create_scrape_run(status: "running", started_at: Time.current, finished_at: nil)

    assert_nil run.duration_seconds
  end

  test "duration_seconds measures the elapsed time" do
    started = Time.utc(2026, 10, 3, 12, 0, 0)
    run = create_scrape_run(status: "succeeded", started_at: started,
                            finished_at: started + 12.seconds)

    assert_in_delta 12.0, run.duration_seconds, 0.001
  end
end
