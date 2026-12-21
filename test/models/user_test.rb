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
end
