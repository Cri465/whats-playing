require "test_helper"

class Users::DeleteOldGuestsJobTest < ActiveSupport::TestCase
  test "runs on the within_1_day queue" do
    assert_equal "within_1_day", Users::DeleteOldGuestsJob.queue_name
  end

  test "deletes guests last seen over 90 days ago, with their follows" do
    guest = users(:kim)
    guest.follow(cinemas(:odeon_hull))
    guest.update!(last_visited_at: 90.days.ago - 1.minute)
    assert_difference -> { User.count } => -1, -> { UserCinema.count } => -1 do
      Users::DeleteOldGuestsJob.perform_now
    end
    assert_not User.exists?(guest.id)
  end

  test "keeps guests seen within 90 days, and their follows" do
    guest = users(:kim)
    guest.follow(cinemas(:odeon_hull))
    guest.update!(last_visited_at: 90.days.ago + 1.minute)
    assert_no_difference [ -> { User.count }, -> { UserCinema.count } ] do
      Users::DeleteOldGuestsJob.perform_now
    end
  end

  test "never deletes accounts" do
    User.where(guest: false).update_all(created_at: 1.year.ago, last_visited_at: 1.year.ago)
    users(:jo).update!(last_visited_at: nil)
    assert_no_difference -> { User.count } do
      Users::DeleteOldGuestsJob.perform_now
    end
  end
end
