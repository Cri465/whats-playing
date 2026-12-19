require "test_helper"

class Films::MatcherTest < ActiveSupport::TestCase
  setup { @chain = create_chain }

  def match(raw_title) = Films::Matcher.call(raw_title: raw_title, chain: @chain)

  test "matches a title and year" do
    film = create_film(title: "Dune", year: 2021)
    create_film(title: "Dune", year: 1984)
    assert_equal film, match("Dune (2021)").film
  end

  test "matches the title alone when one film has it" do
    film = create_film(title: "Vertigo", year: 1958)
    assert_equal film, match("VERTIGO").film
  end

  test "returns the normalized title" do
    result = match("Vertigo (1958) 4K")
    assert_equal "vertigo", result.normalized.title
    assert_equal 1958, result.normalized.year
    assert_equal [ "4K" ], result.normalized.tokens
  end

  test "two films with the title and no year in the title give none" do
    create_film(title: "Dune", year: 1984)
    create_film(title: "Dune", year: 2021)
    assert_nil match("Dune").film
  end

  test "a film of unknown year and one of known year with the title give none" do
    create_film(title: "Dune", year: nil)
    create_film(title: "Dune", year: 2021)
    assert_nil match("Dune").film
  end

  test "a title with a year doesn't match a film of a different year" do
    create_film(title: "Dune", year: 2021)
    assert_nil match("Dune (1984)").film
  end

  test "a title with a year matches a film of unknown year" do
    film = create_film(title: "Dune", year: nil)
    assert_equal film, match("Dune (1984)").film
  end

  test "a title with a year prefers the film of that year over one of unknown year" do
    create_film(title: "Dune", year: nil)
    film = create_film(title: "Dune", year: 1984)
    assert_equal film, match("Dune (1984)").film
  end

  test "a blank title gives none" do
    create_film(title: "Vertigo")
    [ nil, "", "  ", "4K" ].each { |raw| assert_nil match(raw).film, raw.inspect }
  end

  test "no film gives none, with no alias yet" do
    result = match("Unknown")
    assert_nil result.film
    assert_nil result.film_alias
  end
end
