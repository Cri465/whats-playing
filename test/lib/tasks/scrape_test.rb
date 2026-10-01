require "test_helper"
require "rake"

class ScrapeTaskTest < ActiveSupport::TestCase
  setup do
    Rails.application.load_tasks if Rake::Task.tasks.empty?
  end

  test "scrape:all continues after one chain fails" do
    chain1 = create_chain(slug: "good-chain", scraper_key: "fixture")
    chain2 = create_chain(slug: "bad-chain", scraper_key: "nonexistent")
    chain3 = create_chain(slug: "another-good-chain", scraper_key: "fixture")

    output = capture_io do
      Rake::Task["scrape:all"].execute
    end.join

    assert_equal 3, ScrapeRun.count
    assert_equal "succeeded", ScrapeRun.find_by(chain: chain1).status
    assert_equal "failed", ScrapeRun.find_by(chain: chain2).status
    assert_equal "succeeded", ScrapeRun.find_by(chain: chain3).status
    assert_match "bad-chain", output
    assert_match "failed", output
  end
end
