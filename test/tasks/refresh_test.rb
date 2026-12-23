require "test_helper"
require "rake"

class RefreshTasksTest < ActiveSupport::TestCase
  setup do
    Rails.application.load_tasks unless Rake::Task.task_defined?("refresh:report")
  end

  def run_task(name)
    task = Rake::Task[name]
    task.reenable
    capture_io { task.invoke }.first
  end

  test "prints a block per chain, with - for unfetched slots" do
    travel_to Time.find_zone("London").local(2026, 12, 21, 12)
    add_vue_showing(created_at: Time.find_zone("London").local(2026, 12, 15, 10, 0)) # Tuesday, slot 3
    ScrapeRun.create!(chain: chains(:vue), status: "succeeded", started_at: Time.find_zone("London").local(2026, 12, 15, 10, 30))

    output = run_task("refresh:report")
    ChainGems.all.each { |chain_gem| assert_match(/^#{chain_gem.slug} /, output) }
    assert_equal 5, output.lines.grep(/^\w+ \(/).size
    assert_equal %w[Tue - - - 1 - - - -], vue_row(output, "Tue")
    assert_equal %w[Mon] + %w[-] * 8, vue_row(output, "Mon")
  end

  test "prints a count in an unfetched slot when showings appeared there" do
    travel_to Time.find_zone("London").local(2026, 12, 21, 12)
    add_vue_showing(created_at: Time.find_zone("London").local(2026, 12, 16, 16, 0)) # Wednesday, slot 5

    assert_equal %w[Wed - - - - - 1 - -], vue_row(run_task("refresh:report"), "Wed")
  end

  private

  def add_vue_showing(created_at:)
    cinemas(:vue_hull).update!(first_scraped_at: 20.days.ago)
    Showing.create!(cinema: cinemas(:vue_hull), release: releases(:vertigo_rerelease), starts_at: 2.days.from_now, created_at: created_at)
  end

  def vue_row(output, day)
    output.lines.drop_while { |line| !line.start_with?("vue ") }.find { |line| line.start_with?(day) }.split
  end
end
