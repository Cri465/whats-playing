require "test_helper"

class FilmIdentifierTest < ActiveSupport::TestCase
  include EmptyDatabase
  test "requires film, scheme and value" do
    identifier = FilmIdentifier.new
    assert_not identifier.valid?
    assert_includes identifier.errors[:film], "must exist"
    assert_includes identifier.errors[:scheme], "can't be blank"
    assert_includes identifier.errors[:value], "can't be blank"
  end

  test "scheme must be a known scheme" do
    film = create_film
    assert FilmIdentifier.new(film: film, scheme: "odeon", value: "1").valid?
    assert FilmIdentifier.new(film: film, scheme: "moviexchange", value: "1").valid?
    identifier = FilmIdentifier.new(film: film, scheme: "imdb", value: "1")
    assert_not identifier.valid?
    assert_includes identifier.errors[:scheme], "is not included in the list"
  end

  test "accepts the new schemes" do
    film = create_film
    %w[vue cineworld boxoffice].each do |scheme|
      assert FilmIdentifier.new(film: film, scheme: scheme, value: "1").valid?, scheme
    end
  end

  test "a scheme and value belong to one film" do
    FilmIdentifier.create!(film: create_film, scheme: "odeon", value: "42")
    other = create_film(title: "Other")
    identifier = FilmIdentifier.new(film: other, scheme: "odeon", value: "42")
    assert_not identifier.valid?
    assert_includes identifier.errors[:value], "has already been taken"
    assert_raises(ActiveRecord::RecordNotUnique) do
      FilmIdentifier.insert_all!([ { film_id: other.id, scheme: "odeon", value: "42" } ])
    end
  end

  test "the same value under another scheme is allowed" do
    FilmIdentifier.create!(film: create_film, scheme: "odeon", value: "42")
    assert FilmIdentifier.new(film: create_film(title: "Other"), scheme: "moviexchange", value: "42").valid?
  end
end
