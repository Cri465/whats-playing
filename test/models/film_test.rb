require "test_helper"

class FilmTest < ActiveSupport::TestCase
  test "requires a title" do
    film = Film.new

    assert_not film.valid?
    assert_includes film.errors.attribute_names, :title
  end

  test "derives normalized_title from title on save" do
    film = create_film(title: "The Thing")

    assert_equal "thing", film.normalized_title
  end

  test "updates normalized_title when the title changes" do
    film = create_film(title: "The Thing")
    film.update!(title: "Vertigo")

    assert_equal "vertigo", film.normalized_title
  end

  test "normalized_title is unique per year" do
    create_film(title: "The Thing", year: 1982)

    same_year = Film.new(title: "Thing", year: 1982)
    assert_not same_year.valid?
    assert_includes same_year.errors.attribute_names, :normalized_title

    other_year = Film.new(title: "The Thing", year: 2011)
    assert other_year.valid?
  end

  test "two films with the same normalized title and no year collide" do
    create_film(title: "Heat", year: nil)
    duplicate = Film.new(title: "Heat", year: nil)

    assert_not duplicate.valid?
  end

  test "year must be plausible when given" do
    assert_not Film.new(title: "X", year: 1300).valid?
    assert Film.new(title: "X", year: 1958).valid?
    assert Film.new(title: "X", year: nil).valid?
  end

  test "tmdb_id is unique when present" do
    create_film(title: "Anora", tmdb_id: 1064213)
    duplicate = Film.new(title: "Other", tmdb_id: 1064213)

    assert_not duplicate.valid?
  end

  test "several films may have no tmdb_id" do
    create_film(title: "No TMDB A", year: 1990)

    assert Film.new(title: "No TMDB B", year: 1991).valid?
  end
end
