require "test_helper"

class Films::MatcherTest < ActiveSupport::TestCase
  setup do
    @chain = create_chain
    @vertigo = create_film(title: "Vertigo", year: 1958)
  end

  def match(raw_title, chain: @chain)
    Films::Matcher.call(raw_title: raw_title, chain: chain)
  end

  test "matches on normalized title and parenthesised year" do
    result = match("VERTIGO (1958) – 4K Restoration")

    assert_equal @vertigo, result.film
    assert_equal 1958, result.normalized.year
    assert_equal [ "4K restoration" ], result.normalized.tokens
  end

  test "matches on normalized title alone when only one film carries it" do
    assert_equal @vertigo, match("Vertigo").film
  end

  test "refuses a title-only match when two films share the title" do
    create_film(title: "Vertigo", year: 2021)

    result = match("Vertigo")

    assert_nil result.film
    assert_predicate result.film_alias, :persisted?
    assert_nil result.film_alias.film
  end

  test "prefers the year match when two films share a title" do
    create_film(title: "Vertigo", year: 2021)

    assert_equal @vertigo, match("Vertigo (1958)").film
  end

  test "records an alias on a successful match" do
    result = match("VERTIGO (1958)")

    alias_record = FilmAlias.find_by!(raw_title: "VERTIGO (1958)", source_chain: @chain)
    assert_equal @vertigo, alias_record.film
    assert_equal alias_record, result.film_alias
    assert_equal 1.0, alias_record.confidence
  end

  test "reuses an existing alias without re-running similarity" do
    heat = create_film(title: "Heat", year: 1995)
    FilmAlias.create!(raw_title: "HEAT!!", film: heat, source_chain: @chain, confidence: 0.9)

    result = match("HEAT!!")

    assert_equal heat, result.film
    assert_equal 1, FilmAlias.where(raw_title: "HEAT!!").count
  end

  test "an alias from another chain does not satisfy this chain" do
    other = create_chain(slug: "other")
    FilmAlias.create!(raw_title: "Odd Title", film: @vertigo, source_chain: other)

    result = match("Odd Title")

    assert_nil result.film
  end

  test "an existing unmatched alias is retried rather than short-circuited" do
    FilmAlias.create!(raw_title: "Vertigo", source_chain: @chain)

    result = match("Vertigo")

    assert_equal @vertigo, result.film
    assert_equal @vertigo, FilmAlias.find_by!(raw_title: "Vertigo", source_chain: @chain).film
  end

  test "falls back to trigram similarity for a near miss" do
    create_film(title: "The Lord of the Rings: The Fellowship of the Ring", year: 2001)

    result = match("Lord of the Rings The Fellowship of the Rin")

    assert_equal "The Lord of the Rings: The Fellowship of the Ring", result.film&.title
    assert_operator result.film_alias.confidence, :>=, Films::Matcher::TRIGRAM_THRESHOLD
    assert_operator result.film_alias.confidence, :<, 1.0
  end

  test "does not match a different film that is merely similar" do
    create_film(title: "Alien", year: 1979)
    create_film(title: "Aliens", year: 1986)

    assert_nil match("Alien 3").film
  end

  test "records an unmatched alias for a title it cannot place" do
    result = match("Some Film Nobody Has Heard Of")

    assert_nil result.film
    assert_equal 0.0, result.film_alias.confidence
    assert_includes FilmAlias.unmatched.pluck(:raw_title), "Some Film Nobody Has Heard Of"
  end

  test "repeated misses do not create duplicate aliases" do
    2.times { match("Unknown Thing") }

    assert_equal 1, FilmAlias.where(raw_title: "Unknown Thing", source_chain: @chain).count
  end

  test "a blank title never matches and never raises" do
    result = match("")

    assert_nil result.film
  end
end
