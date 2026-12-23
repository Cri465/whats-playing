require "test_helper"

class FilmAliasTest < ActiveSupport::TestCase
  include EmptyDatabase
  test "raw_title is required" do
    film_alias = FilmAlias.new
    assert_not film_alias.valid?
    assert_includes film_alias.errors[:raw_title], "can't be blank"
  end

  test "chain and film are optional" do
    assert FilmAlias.new(raw_title: "Vertigo").valid?
  end

  test "the same raw_title is invalid within a chain" do
    chain = create_chain
    FilmAlias.create!(raw_title: "Vertigo", source_chain: chain)
    film_alias = FilmAlias.new(raw_title: "Vertigo", source_chain: chain)
    assert_not film_alias.valid?
    assert_includes film_alias.errors[:raw_title], "has already been taken"
  end

  test "the database rejects the same raw_title within a chain" do
    chain = create_chain
    FilmAlias.create!(raw_title: "Vertigo", source_chain: chain)
    assert_raises(ActiveRecord::RecordNotUnique) do
      FilmAlias.new(raw_title: "Vertigo", source_chain: chain).save!(validate: false)
    end
  end

  test "the same raw_title is invalid among aliases with no chain" do
    FilmAlias.create!(raw_title: "Vertigo")
    assert_not FilmAlias.new(raw_title: "Vertigo").valid?
  end

  test "the database rejects the same raw_title among aliases with no chain" do
    FilmAlias.create!(raw_title: "Vertigo")
    assert_raises(ActiveRecord::RecordNotUnique) { FilmAlias.new(raw_title: "Vertigo").save!(validate: false) }
  end

  test "the same raw_title is fine across chains and with no chain" do
    FilmAlias.create!(raw_title: "Vertigo", source_chain: create_chain)
    FilmAlias.create!(raw_title: "Vertigo")
    assert FilmAlias.new(raw_title: "Vertigo", source_chain: create_chain).valid?
  end

  test "confidence defaults to 0" do
    assert_equal 0, FilmAlias.new.confidence
  end

  test "confidence must be between 0 and 1" do
    assert_not FilmAlias.new(raw_title: "A", confidence: 1.1).valid?
    assert_not FilmAlias.new(raw_title: "A", confidence: -0.1).valid?
    assert FilmAlias.new(raw_title: "A", confidence: 1).valid?
  end

  test "unmatched returns aliases with no film" do
    matched = FilmAlias.create!(raw_title: "A", film: create_film)
    unmatched = FilmAlias.create!(raw_title: "B")
    assert_equal [ unmatched ], FilmAlias.unmatched.to_a
    assert_not_includes FilmAlias.unmatched, matched
  end

  test "deleting a film leaves its aliases unmatched" do
    film = create_film
    film_alias = FilmAlias.create!(raw_title: "A", film: film)
    film.destroy!
    assert_nil film_alias.reload.film_id
    assert_includes FilmAlias.unmatched, film_alias
  end

  test "deleting a film without callbacks leaves its aliases unmatched" do
    film = create_film
    film_alias = FilmAlias.create!(raw_title: "A", film: film)
    film.delete
    assert_nil film_alias.reload.film_id
  end

  test "deleting a chain deletes its aliases" do
    chain = create_chain
    FilmAlias.create!(raw_title: "A", source_chain: chain)
    chain.destroy!
    assert_equal 0, FilmAlias.count
  end

  test "deleting a chain without callbacks deletes its aliases" do
    chain = create_chain
    FilmAlias.create!(raw_title: "A", source_chain: chain)
    chain.delete
    assert_equal 0, FilmAlias.count
  end
end
