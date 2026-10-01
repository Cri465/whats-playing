require "test_helper"

class Films::KindInferenceTest < ActiveSupport::TestCase
  SHOWING_DATE = Date.new(2026, 10, 3)

  def infer(film:, tokens: [])
    Films::KindInference.call(film: film, tokens: tokens, showing_date: SHOWING_DATE)
  end

  test "a current film with no decorations is a wide release" do
    film = create_film(title: "Anora", year: 2026)

    assert_equal "wide", infer(film: film)
  end

  test "an old film with no decorations is a re-release" do
    # The common case: chains list a re-release as a bare title.
    film = create_film(title: "Vertigo", year: 1958)

    assert_equal "re_release", infer(film: film)
  end

  test "a film released last year is still treated as a wide release" do
    film = create_film(title: "Recent", year: 2025)

    assert_equal "wide", infer(film: film)
  end

  test "a film with an unknown year falls back to wide" do
    film = create_film(title: "Mystery", year: nil)

    assert_equal "wide", infer(film: film)
  end

  test "re-release tokens mark a current film as a re-release" do
    film = create_film(title: "Anora", year: 2026)

    assert_equal "re_release", infer(film: film, tokens: [ "4K restoration" ])
    assert_equal "re_release", infer(film: film, tokens: [ "remastered" ])
    assert_equal "re_release", infer(film: film, tokens: [ "anniversary" ])
    assert_equal "re_release", infer(film: film, tokens: [ "re-release" ])
  end

  test "a preview token wins over the year fallback" do
    film = create_film(title: "Vertigo", year: 1958)

    assert_equal "preview", infer(film: film, tokens: [ "preview" ])
  end

  test "an event token wins over everything" do
    film = create_film(title: "Vertigo", year: 1958)

    assert_equal "special", infer(film: film, tokens: [ "Q&A", "4K restoration" ])
    assert_equal "special", infer(film: film, tokens: [ "relaxed screening" ])
    assert_equal "special", infer(film: film, tokens: [ "parent & baby" ])
    assert_equal "special", infer(film: film, tokens: [ "single screening" ])
  end

  test "format-only tokens do not change the kind" do
    current = create_film(title: "Wicked", year: 2026)

    assert_equal "wide", infer(film: current, tokens: [ "IMAX", "Dolby", "70mm", "subtitled" ])
  end

  test "format tokens still allow the year fallback to fire" do
    old = create_film(title: "Lawrence of Arabia", year: 1962)

    assert_equal "re_release", infer(film: old, tokens: [ "70mm" ])
  end

  test "every token the normalizer can emit is classified without raising" do
    film = create_film(title: "Vertigo", year: 1958)
    every_token = Films::TitleNormalizer::DECORATIONS.filter_map(&:last).uniq

    every_token.each do |token|
      assert_includes %w[wide re_release preview special], infer(film: film, tokens: [ token ])
    end
  end
end
