require "test_helper"

class UserCinemaTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  test "favourite defaults to false" do
    follow = UserCinema.create!(user: users(:jo), cinema: cinemas(:odeon_hull))
    assert_equal false, follow.favourite
  end

  test "a user follows a cinema once" do
    again = { user: users(:sam), cinema: cinemas(:odeon_hull) }
    assert_not UserCinema.new(again).valid?
    assert_raises(ActiveRecord::RecordNotUnique) { UserCinema.new(again).save!(validate: false) }
  end

  test "users reach their cinemas through follows" do
    assert_equal [ cinemas(:odeon_hull) ], users(:sam).cinemas.to_a
  end

  test "deleting a user deletes the follow but not the cinema" do
    assert_difference -> { UserCinema.count }, -1 do
      users(:sam).destroy!
    end
    assert Cinema.exists?(cinemas(:odeon_hull).id)
  end

  test "deleting a cinema deletes the follow but not the user" do
    cinema = cinemas(:odeon_hull)
    assert_difference -> { UserCinema.count }, -1 do
      cinema.destroy!
    end
    assert User.exists?(users(:sam).id)
  end

  test "the database deletes follows when a user or cinema is deleted directly" do
    follow = user_cinemas(:sam_odeon_hull)
    follow.user.delete
    assert_not UserCinema.exists?(follow.id)
    follow = UserCinema.create!(user: users(:jo), cinema: cinemas(:vue_hull))
    follow.cinema.delete
    assert_not UserCinema.exists?(follow.id)
  end

  test "following a stale cinema queues an urgent refresh" do
    cinema = cinemas(:odeon_hull)
    assert_enqueued_with(job: Showings::RefreshCinemaJob, args: [ cinema ], queue: "within_5_seconds") do
      UserCinema.create!(user: users(:jo), cinema: cinema)
    end
  end

  test "following a fresh cinema queues nothing" do
    cinema = cinemas(:odeon_hull)
    cinema.update!(last_scraped_at: 1.minute.ago)
    assert_no_enqueued_jobs do
      UserCinema.create!(user: users(:jo), cinema: cinema)
    end
  end
end
