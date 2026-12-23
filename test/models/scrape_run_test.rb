require "test_helper"

class ScrapeRunTest < ActiveSupport::TestCase
  include EmptyDatabase
  test "a chain is required" do
    run = ScrapeRun.new(status: "running")
    assert_not run.valid?
    assert_includes run.errors[:chain], "must exist"
  end

  test "an unknown status is invalid" do
    run = ScrapeRun.new(chain: create_chain, status: "sleeping")
    assert_not run.valid?
    assert_includes run.errors[:status], "is not included in the list"
  end

  test "every listed status is valid" do
    assert_equal %w[running succeeded failed], ScrapeRun::STATUSES
    chain = create_chain
    ScrapeRun::STATUSES.each { |status| assert ScrapeRun.new(chain: chain, status: status).valid?, status }
  end

  test "counters default to 0" do
    run = create_scrape_run
    assert_equal [ 0, 0, 0 ], [ run.showings_created, run.showings_updated, run.showings_skipped ]
  end

  test "create_scrape_run uses the chain it is given" do
    chain = create_chain
    assert_no_difference "Chain.count" do
      assert_equal chain, create_scrape_run(chain: chain).chain
    end
  end

  test "deleting a chain deletes its runs" do
    run = create_scrape_run
    run.chain.destroy
    assert_not ScrapeRun.exists?(run.id)
  end

  test "the database deletes runs when a chain is deleted without callbacks" do
    run = create_scrape_run
    run.chain.delete
    assert_not ScrapeRun.exists?(run.id)
  end

  test "succeed! marks it succeeded and finished" do
    run = create_scrape_run(status: "running")
    run.succeed!
    run.reload
    assert_equal "succeeded", run.status
    assert_not_nil run.finished_at
  end

  test "fail! records status, finish and the error with its first backtrace line, reloading first" do
    run = create_scrape_run(status: "running")
    run.showings_created = 5
    error = RuntimeError.new("boom")
    error.set_backtrace([ "a.rb:1", "b.rb:2" ])
    run.fail!(error)
    run.reload
    assert_equal "failed", run.status
    assert_not_nil run.finished_at
    assert_equal "RuntimeError: boom (a.rb:1)", run.error_message
    assert_equal 0, run.showings_created
  end

  test "summary lists the counts, and the error when there is one" do
    run = create_scrape_run(status: "succeeded", showings_created: 3, showings_updated: 2, showings_skipped: 1)
    assert_equal "succeeded, 3 created, 2 updated, 1 skipped", run.summary
    run.error_message = "Boom"
    assert_equal "succeeded, 3 created, 2 updated, 1 skipped: Boom", run.summary
  end
end
