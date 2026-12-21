require "test_helper"

class UserCinemaTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  test "favourite and muted default to false" do
    follow = UserCinema.create!(user: create_user, cinema: create_cinema)
    assert_equal false, follow.favourite
    assert_equal false, follow.muted
  end

  test "a user follows a cinema once" do
    user = create_user
    cinema = create_cinema
    UserCinema.create!(user: user, cinema: cinema)
    assert_not UserCinema.new(user: user, cinema: cinema).valid?
    assert_raises(ActiveRecord::RecordNotUnique) do
      UserCinema.new(user: user, cinema: cinema).save!(validate: false)
    end
  end

  test "users reach their cinemas through follows" do
    user = create_user
    cinema = create_cinema
    UserCinema.create!(user: user, cinema: cinema)
    assert_equal [ cinema ], user.cinemas.to_a
  end

  test "deleting a user deletes the follow but not the cinema" do
    user = create_user
    cinema = create_cinema
    UserCinema.create!(user: user, cinema: cinema)
    assert_difference -> { UserCinema.count }, -1 do
      user.destroy!
    end
    assert Cinema.exists?(cinema.id)
  end

  test "deleting a cinema deletes the follow but not the user" do
    user = create_user
    cinema = create_cinema
    UserCinema.create!(user: user, cinema: cinema)
    assert_difference -> { UserCinema.count }, -1 do
      cinema.destroy!
    end
    assert User.exists?(user.id)
  end

  test "the database deletes follows when a user or cinema is deleted directly" do
    follow = UserCinema.create!(user: create_user, cinema: create_cinema)
    follow.user.delete
    assert_not UserCinema.exists?(follow.id)
    follow = UserCinema.create!(user: create_user, cinema: create_cinema)
    follow.cinema.delete
    assert_not UserCinema.exists?(follow.id)
  end

  test "following a stale cinema queues an urgent refresh" do
    cinema = create_cinema(site_slug: "a")
    assert_enqueued_with(job: Showings::RefreshCinemaJob, args: [ cinema ], queue: "within_5_seconds") do
      UserCinema.create!(user: create_user, cinema: cinema)
    end
  end

  test "following a fresh cinema queues nothing" do
    cinema = create_cinema(site_slug: "a", last_scraped_at: 1.minute.ago)
    assert_no_enqueued_jobs do
      UserCinema.create!(user: create_user, cinema: cinema)
    end
  end

  test "muted follows and Current.skip_refresh queue nothing" do
    assert_no_enqueued_jobs do
      UserCinema.create!(user: create_user, cinema: create_cinema(site_slug: "a"), muted: true)
      Current.set(skip_refresh: true) do
        UserCinema.create!(user: create_user, cinema: create_cinema(site_slug: "b"))
      end
    end
  end
end
