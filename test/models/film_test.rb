require "test_helper"

class FilmTest < ActiveSupport::TestCase
  test "verified and unverified scopes split films by tmdb_id" do
    verified = create_film(title: "Hamlet", year: 1996, tmdb_id: "10549")
    unverified = create_film(title: "Vertigo", year: 1958)
    assert_equal [ verified ], Film.verified.to_a
    assert_equal [ unverified ], Film.unverified.to_a
  end

  test "verified? is true only with a tmdb_id" do
    assert create_film(title: "Hamlet", year: 1996, tmdb_id: "10549").verified?
    assert_not create_film(title: "Vertigo", year: 1958).verified?
  end

  test "title is required" do
    film = Film.new
    assert_not film.valid?
    assert_includes film.errors[:title], "can't be blank"
  end

  test "normalized_title is set on create" do
    assert_equal "amelie", create_film(title: "The Amélie", year: 2001).normalized_title
  end

  test "normalized_title follows the title when it changes" do
    film = create_film(title: "Vertigo")
    film.update!(title: "Rear Window")
    assert_equal "rear window", film.reload.normalized_title
  end

  test "the same normalized title and year is invalid" do
    create_film(title: "Vertigo", year: 1958)
    film = Film.new(title: "VERTIGO", year: 1958)
    assert_not film.valid?
    assert_includes film.errors[:normalized_title], "has already been taken"
  end

  test "the same normalized title with different years is fine" do
    create_film(title: "Dune", year: 1984)
    assert Film.new(title: "Dune", year: 2021).valid?
  end

  test "two films with no year and the same normalized title collide" do
    create_film(title: "Dune", year: nil)
    film = Film.new(title: "dune", year: nil)
    assert_not film.valid?
    assert_includes film.errors[:normalized_title], "has already been taken"
  end

  test "the database rejects the same normalized title and year" do
    create_film(title: "Vertigo", year: 1958)
    assert_raises(ActiveRecord::RecordNotUnique) { Film.new(title: "Vertigo", year: 1958).save!(validate: false) }
  end

  test "the database rejects two films with no year and the same normalized title" do
    create_film(title: "Dune", year: nil)
    assert_raises(ActiveRecord::RecordNotUnique) { Film.new(title: "Dune", year: nil).save!(validate: false) }
  end

  test "a film with no year and one with a year can share a normalized title" do
    create_film(title: "Dune", year: nil)
    assert Film.new(title: "Dune", year: 2021).valid?
  end

  test "year 1887 is invalid and 1888 is fine" do
    assert_not Film.new(title: "A", year: 1887).valid?
    assert Film.new(title: "A", year: 1888).valid?
  end

  test "a year more than two years ahead is invalid" do
    this_year = Date.current.year
    assert Film.new(title: "A", year: this_year + 2).valid?
    film = Film.new(title: "A", year: this_year + 3)
    assert_not film.valid?
    assert_not_empty film.errors[:year]
  end

  test "a duplicate tmdb_id is invalid" do
    create_film(title: "Vertigo", year: 1958, tmdb_id: "426")
    film = Film.new(title: "Other", year: 2000, tmdb_id: "426")
    assert_not film.valid?
    assert_includes film.errors[:tmdb_id], "has already been taken"
  end

  test "the database rejects a duplicate tmdb_id" do
    create_film(title: "Vertigo", year: 1958, tmdb_id: "426")
    assert_raises(ActiveRecord::RecordNotUnique) { Film.new(title: "Other", year: 2000, tmdb_id: "426").save!(validate: false) }
  end

  test "several films can have no tmdb_id" do
    create_film(title: "One", year: 2000, tmdb_id: nil)
    create_film(title: "Two", year: 2000, tmdb_id: "")
    assert_nothing_raised { create_film(title: "Three", year: 2000, tmdb_id: nil) }
  end

  test "destroying a film removes its identifiers" do
    film = create_film
    FilmIdentifier.create!(film: film, scheme: "odeon", value: "42")
    film.destroy!
    assert_equal 0, FilmIdentifier.count
  end
end
