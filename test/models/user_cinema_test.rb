require "test_helper"

class UserCinemaTest < ActiveSupport::TestCase
  setup do
    @user = create_user
    @cinema = create_cinema
  end

  test "requires a user and a cinema" do
    record = UserCinema.new

    assert_not record.valid?
    assert_includes record.errors.attribute_names, :user
    assert_includes record.errors.attribute_names, :cinema
  end

  test "a user may follow a cinema only once" do
    UserCinema.create!(user: @user, cinema: @cinema)
    duplicate = UserCinema.new(user: @user, cinema: @cinema)

    assert_not duplicate.valid?
    assert_includes duplicate.errors.attribute_names, :cinema_id
  end

  test "favourite and muted default to false" do
    record = UserCinema.create!(user: @user, cinema: @cinema)

    assert_not record.favourite?
    assert_not record.muted?
  end

  test "exposes the follow from both sides" do
    UserCinema.create!(user: @user, cinema: @cinema)

    assert_equal [ @cinema ], @user.cinemas.to_a
    assert_equal [ @user ], @cinema.followers.to_a
  end

  test "destroying a user removes the follow but not the cinema" do
    UserCinema.create!(user: @user, cinema: @cinema)

    @user.destroy!

    assert_equal 0, UserCinema.count
    assert Cinema.exists?(@cinema.id)
  end
end
