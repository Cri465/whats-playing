require "test_helper"

class UserCinemaTest < ActiveSupport::TestCase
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
end
