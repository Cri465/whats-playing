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
    create_user(email: "a@example.com")
    assert_not User.new(email: "A@example.com", password: "password123").valid?
  end

  test "the builder makes a valid user" do
    assert create_user.persisted?
  end

  test "admin defaults to false" do
    assert_equal false, create_user.reload.admin
  end

  test "search radius defaults to 10" do
    assert_equal 10, User.new.search_radius_miles
  end

  test "search radius must be between 1 and 500" do
    user = create_user
    [ 0, 501 ].each do |radius|
      user.search_radius_miles = radius
      assert_not user.valid?, "#{radius} should be invalid"
    end
    [ 1, 500 ].each do |radius|
      user.search_radius_miles = radius
      assert user.valid?, "#{radius} should be valid"
    end
  end

  test "coordinates are range checked" do
    user = create_user
    user.home_latitude = 91
    assert_not user.valid?
    user.home_latitude = 51.5
    user.home_longitude = 181
    assert_not user.valid?
    user.home_longitude = -0.12
    assert user.valid?
  end

  test "new accounts are not located" do
    assert_not create_user.located?
  end

  test "located needs both coordinates" do
    assert_not User.new(home_latitude: 51.5).located?
    assert_not User.new(home_longitude: -0.12).located?
    assert User.new(home_latitude: 51.5, home_longitude: -0.12).located?
  end

  test "followed_cinemas is unmuted follows, newest first" do
    user = create_user
    old = create_cinema(site_slug: "old")
    new = create_cinema(site_slug: "new")
    muted = create_cinema(site_slug: "muted")
    user.user_cinemas.create!(cinema: old, created_at: 2.days.ago)
    user.user_cinemas.create!(cinema: new, created_at: 1.day.ago)
    user.user_cinemas.create!(cinema: muted, muted: true)
    create_cinema(site_slug: "other")
    assert_equal [ new, old ], user.followed_cinemas.to_a
  end

  test "follow creates a follow once" do
    user = create_user
    cinema = create_cinema(site_slug: "a")
    first = user.follow(cinema)
    assert_kind_of UserCinema, first
    assert_equal first, user.follow(cinema)
    assert_equal 1, user.user_cinemas.count
  end

  test "follow queues the cinema's refresh" do
    user = create_user
    cinema = create_cinema(site_slug: "a")
    assert_enqueued_jobs 1, only: Showings::RefreshCinemaJob do
      user.follow(cinema)
    end
  end

  test "unfollow removes the follow, and is harmless when not following" do
    user = create_user
    cinema = create_cinema(site_slug: "a")
    user.follow(cinema)
    user.unfollow(cinema)
    assert_equal 0, user.user_cinemas.count
    assert_nothing_raised { user.unfollow(cinema) }
  end

  test "mute and unmute flip muted" do
    user = create_user
    cinema = create_cinema(site_slug: "a")
    follow = user.follow(cinema)
    user.mute(cinema)
    assert follow.reload.muted
    user.unmute(cinema)
    assert_not follow.reload.muted
  end

  test "mute raises when not following" do
    user = create_user
    cinema = create_cinema(site_slug: "a")
    assert_raises(ActiveRecord::RecordNotFound) { user.mute(cinema) }
    assert_raises(ActiveRecord::RecordNotFound) { user.unmute(cinema) }
  end

  def queued_refreshes
    enqueued_jobs.select { |job| job["job_class"] == "Showings::RefreshCinemaJob" }.map do |job|
      [ job["arguments"].first["_aj_globalid"][/\d+\z/].to_i, job["queue_name"] ]
    end
  end

  test "refresh_stale_cinemas queues the newest 10 urgently and the rest within 5 minutes" do
    user = create_user
    cinemas = Array.new(12) do |i|
      cinema = create_cinema(site_slug: "c#{i}")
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

  test "refresh_stale_cinemas skips fresh and muted cinemas" do
    user = create_user
    stale, fresh, muted = %w[a b c].map { |slug| create_cinema(site_slug: slug) }
    [ stale, fresh, muted ].each { |cinema| user.follow(cinema) }
    user.mute(muted)
    Cinema.update_all(refresh_attempted_at: nil)
    fresh.update!(refresh_attempted_at: Time.current)
    clear_enqueued_jobs

    assert_equal [ stale.id ], user.refresh_stale_cinemas.map(&:id)
    assert_equal [ [ stale.id, "within_5_seconds" ] ], queued_refreshes
  end
end
