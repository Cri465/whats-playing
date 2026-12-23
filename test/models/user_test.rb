require "test_helper"

class UserTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  test "email and password are required" do
    user = User.new
    assert_not user.valid?
    assert user.errors.added?(:email, :blank)
    assert user.errors.added?(:password, :blank)
  end

  test "a duplicate email is invalid" do
    assert_not User.new(email: "JO@example.com", password: "password123").valid?
  end

  test "admin defaults to false" do
    assert_equal false, User.create!(email: "new@example.com", password: "password123").reload.admin
  end

  test "followed_cinemas is newest follow first" do
    user = users(:jo)
    old = cinemas(:odeon_hull)
    new = cinemas(:vue_hull)
    user.user_cinemas.create!(cinema: old, created_at: 2.days.ago)
    user.user_cinemas.create!(cinema: new, created_at: 1.day.ago)
    assert_equal [ new, old ], user.followed_cinemas.to_a
  end

  test "follow creates a follow once" do
    user = users(:jo)
    cinema = cinemas(:odeon_hull)
    first = user.follow(cinema)
    assert_kind_of UserCinema, first
    assert_equal first, user.follow(cinema)
    assert_equal [ cinema ], user.cinemas.to_a
  end

  test "follow queues the cinema's refresh" do
    user = users(:jo)
    cinema = cinemas(:odeon_hull)
    assert_enqueued_jobs 1, only: Showings::RefreshCinemaJob do
      user.follow(cinema)
    end
  end

  test "unfollow removes the follow, and is harmless when not following" do
    user = users(:jo)
    cinema = cinemas(:odeon_hull)
    user.follow(cinema)
    user.unfollow(cinema)
    assert_equal 0, user.user_cinemas.count
    assert_nothing_raised { user.unfollow(cinema) }
  end

  def queued_refreshes
    enqueued_jobs.select { |job| job["job_class"] == "Showings::RefreshCinemaJob" }.map do |job|
      [ job["arguments"].first["_aj_globalid"][/\d+\z/].to_i, job["queue_name"] ]
    end
  end

  test "refresh_stale_cinemas queues the newest 10 urgently and the rest within 5 minutes" do
    user = users(:jo)
    cinemas = Array.new(12) do |i|
      cinema = chains(:vue).cinemas.create!(name: "Vue #{i}", site_slug: "c#{i}")
      UserCinema.create!(user:, cinema:, created_at: (12 - i).hours.ago)
      cinema
    end
    Cinema.update_all(refresh_attempted_at: nil)
    clear_enqueued_jobs

    queued = user.refresh_stale_cinemas

    newest_first = cinemas.reverse
    assert_equal newest_first.map(&:id), queued.map(&:id)
    expected = newest_first.each_with_index.map { |c, i| [ c.id, i < 10 ? "within_5_seconds" : "within_5_minutes" ] }
    assert_equal expected, queued_refreshes
  end

  test "refresh_stale_cinemas skips fresh cinemas" do
    user = users(:jo)
    stale, fresh = cinemas(:odeon_hull, :vue_hull)
    [ stale, fresh ].each { |cinema| user.follow(cinema) }
    Cinema.update_all(refresh_attempted_at: nil)
    fresh.update!(refresh_attempted_at: Time.current)
    clear_enqueued_jobs

    assert_equal [ stale.id ], user.refresh_stale_cinemas.map(&:id)
    assert_equal [ [ stale.id, "within_5_seconds" ] ], queued_refreshes
  end
end
