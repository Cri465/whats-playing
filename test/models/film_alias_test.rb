require "test_helper"

class FilmAliasTest < ActiveSupport::TestCase
  test "requires a raw_title" do
    record = FilmAlias.new

    assert_not record.valid?
    assert_includes record.errors.attribute_names, :raw_title
  end

  test "is valid with no film, representing an unresolved title" do
    record = FilmAlias.new(raw_title: "Mystery Film", source_chain: create_chain)

    assert record.valid?
    assert record.save
    assert_nil record.film
  end

  test "raw_title is unique per source chain and reusable across chains" do
    picturehouse = create_chain(slug: "picturehouse")
    curzon = create_chain(slug: "curzon")
    FilmAlias.create!(raw_title: "VERTIGO (1958)", source_chain: picturehouse)

    cross_chain = FilmAlias.new(raw_title: "VERTIGO (1958)", source_chain: curzon)
    assert cross_chain.valid?

    same_chain = FilmAlias.new(raw_title: "VERTIGO (1958)", source_chain: picturehouse)
    assert_not same_chain.valid?
    assert_includes same_chain.errors.attribute_names, :raw_title
  end

  test "raw_title is unique among chainless aliases" do
    FilmAlias.create!(raw_title: "VERTIGO", source_chain: nil)
    duplicate = FilmAlias.new(raw_title: "VERTIGO", source_chain: nil)

    assert_not duplicate.valid?
  end

  test "unmatched scope returns only aliases with no film" do
    film = create_film(title: "Vertigo", year: 1958)
    chain = create_chain
    matched = FilmAlias.create!(raw_title: "VERTIGO (1958)", film: film, source_chain: chain)
    unmatched = FilmAlias.create!(raw_title: "Who Knows", source_chain: chain)

    assert_equal [ unmatched ], FilmAlias.unmatched.to_a
    assert_equal [ matched ], FilmAlias.matched.to_a
  end

  test "confidence defaults to zero and is bounded" do
    record = FilmAlias.create!(raw_title: "X", source_chain: create_chain)

    assert_equal 0.0, record.confidence
    assert_not FilmAlias.new(raw_title: "Y", confidence: 1.5).valid?
    assert_not FilmAlias.new(raw_title: "Y", confidence: -0.1).valid?
  end
end
