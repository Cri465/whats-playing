require "test_helper"

class UserFilmTest < ActiveSupport::TestCase
  setup do
    @user = create_user
    @film = create_film
  end

  test "requires a user and a film" do
    record = UserFilm.new

    assert_not record.valid?
    assert_includes record.errors.attribute_names, :user
    assert_includes record.errors.attribute_names, :film
  end

  test "a user may watchlist a film only once" do
    UserFilm.create!(user: @user, film: @film)

    assert_not UserFilm.new(user: @user, film: @film).valid?
  end

  test "exposes the watchlist from both sides" do
    UserFilm.create!(user: @user, film: @film)

    assert_equal [ @film ], @user.films.to_a
    assert_equal [ @user ], @film.watchers.to_a
  end
end
