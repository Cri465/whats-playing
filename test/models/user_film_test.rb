require "test_helper"

class UserFilmTest < ActiveSupport::TestCase
  include EmptyDatabase
  test "a user watchlists a film once" do
    user = create_user
    film = create_film
    UserFilm.create!(user: user, film: film)
    assert_not UserFilm.new(user: user, film: film).valid?
    assert_raises(ActiveRecord::RecordNotUnique) do
      UserFilm.new(user: user, film: film).save!(validate: false)
    end
  end

  test "users reach their films through the watchlist" do
    user = create_user
    film = create_film
    UserFilm.create!(user: user, film: film)
    assert_equal [ film ], user.films.to_a
  end

  test "deleting a user deletes the watchlist row but not the film" do
    user = create_user
    film = create_film
    UserFilm.create!(user: user, film: film)
    assert_difference -> { UserFilm.count }, -1 do
      user.destroy!
    end
    assert Film.exists?(film.id)
  end

  test "deleting a film deletes the watchlist row but not the user" do
    user = create_user
    film = create_film
    UserFilm.create!(user: user, film: film)
    assert_difference -> { UserFilm.count }, -1 do
      film.destroy!
    end
    assert User.exists?(user.id)
  end

  test "the database deletes watchlist rows when a user or film is deleted directly" do
    row = UserFilm.create!(user: create_user, film: create_film)
    row.user.delete
    assert_not UserFilm.exists?(row.id)
    row = UserFilm.create!(user: create_user, film: create_film(title: "Psycho", year: 1960))
    row.film.delete
    assert_not UserFilm.exists?(row.id)
  end
end
