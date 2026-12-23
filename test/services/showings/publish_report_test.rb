require "test_helper"

class Showings::PublishReportTest < ActiveSupport::TestCase
  setup do
    # A Monday, 12:00 London.
    travel_to Time.find_zone("London").local(2026, 6, 8, 12, 0)
    @chain = chains(:vue)
    @cinema = cinemas(:vue_hull)
    @cinema.update!(first_scraped_at: 20.days.ago)
  end

  def showing_created_at(time, cinema: @cinema)
    @minutes = (@minutes || 0) + 1 # so no two showings are the same
    Showing.create!(cinema: cinema, release: releases(:vertigo_rerelease), starts_at: 2.days.from_now + @minutes.minutes, created_at: time)
  end

  def cell(rows, weekday, slot) = rows.find { |row| row[0] == weekday && row[1] == slot }

  test "returns 56 rows" do
    rows = Showings::PublishReport.call(chain: @chain)
    assert_equal 56, rows.size
    assert_equal (0..6).to_a, rows.map(&:first).uniq.sort
    assert_equal 56, rows.map { |row| row.first(2) }.uniq.size
  end

  test "counts new showings by London weekday and slot" do
    zone = Time.find_zone("London")
    # Tuesday 00:30 in London is Monday 23:30 UTC (BST), so UTC would say Monday, slot 7.
    showing_created_at(zone.local(2026, 6, 2, 0, 30))
    showing_created_at(zone.local(2026, 6, 2, 2, 59))
    showing_created_at(zone.local(2026, 6, 4, 14, 0))
    showing_created_at(zone.local(2026, 4, 1, 14, 0)) # before since
    rows = Showings::PublishReport.call(chain: @chain)
    assert_equal 2, cell(rows, 2, 0)[2]
    assert_equal 1, cell(rows, 4, 4)[2]
    assert_equal 3, rows.sum { |row| row[2] }
  end

  test "leaves out a cinema's first import" do
    zone = Time.find_zone("London")
    @cinema.update!(first_scraped_at: zone.local(2026, 6, 2, 9, 30))
    showing_created_at(zone.local(2026, 6, 2, 9, 29))
    showing_created_at(zone.local(2026, 6, 2, 9, 30))
    showing_created_at(zone.local(2026, 6, 2, 15, 0))
    rows = Showings::PublishReport.call(chain: @chain)
    assert_equal 1, rows.sum { |row| row[2] }
    assert_equal 1, cell(rows, 2, 5)[2]
  end

  test "ignores other chains" do
    cinemas(:odeon_hull).update!(first_scraped_at: 20.days.ago)
    showing_created_at(2.days.ago, cinema: cinemas(:odeon_hull))
    assert_equal 0, Showings::PublishReport.call(chain: @chain).sum { |row| row[2] }
  end

  test "marks slots that were fetched" do
    zone = Time.find_zone("London")
    ScrapeRun.create!(chain: @chain, status: "succeeded", started_at: zone.local(2026, 6, 3, 10, 0))
    ScrapeRun.create!(chain: @chain, status: "failed", started_at: zone.local(2026, 6, 4, 10, 0))
    ScrapeRun.create!(chain: @chain, status: "succeeded", started_at: zone.local(2026, 4, 1, 10, 0))
    ScrapeRun.create!(chain: chains(:odeon), status: "succeeded", started_at: zone.local(2026, 6, 5, 10, 0))
    fetched = Showings::PublishReport.call(chain: @chain).select(&:last).map { |row| row.first(2) }
    assert_equal [ [ 3, 3 ] ], fetched
  end
end
