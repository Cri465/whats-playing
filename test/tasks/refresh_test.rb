require "test_helper"
require "rake"

class RefreshTasksTest < ActiveSupport::TestCase
  include EmptyDatabase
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
    chain = create_chain(slug: "vue")
    cinema = create_cinema(chain: chain, first_scraped_at: 20.days.ago)
    showing = create_showing(cinema: cinema)
    showing.update_columns(created_at: Time.find_zone("London").local(2026, 12, 15, 10, 0)) # Tuesday, slot 3
    create_scrape_run(chain: chain, status: "succeeded", started_at: Time.find_zone("London").local(2026, 12, 15, 10, 30))

    output = run_task("refresh:report")
    ChainGems.all.each { |chain_gem| assert_match(/^#{chain_gem.slug} /, output) }
    assert_equal 5, output.lines.grep(/^\w+ \(/).size
    tuesday = output.lines.find { |line| line.start_with?("Tue") }
    assert_equal %w[Tue - - - 1 - - - -], tuesday.split
    assert_equal %w[Mon] + %w[-] * 8, output.lines.find { |line| line.start_with?("Mon") }.split
  end

  test "prints a count in an unfetched slot when showings appeared there" do
    travel_to Time.find_zone("London").local(2026, 12, 21, 12)
    chain = create_chain(slug: "vue")
    cinema = create_cinema(chain: chain, first_scraped_at: 20.days.ago)
    create_showing(cinema: cinema).update_columns(created_at: Time.find_zone("London").local(2026, 12, 16, 16, 0)) # Wednesday, slot 5

    wednesday = run_task("refresh:report").lines.find { |line| line.start_with?("Wed") }
    assert_equal %w[Wed - - - - - 1 - -], wednesday.split
  end
end
