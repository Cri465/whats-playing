require "test_helper"

class Films::TitleNormalizerTest < ActiveSupport::TestCase
  def normalize(raw)
    Films::TitleNormalizer.call(raw)
  end

  # --- basic cleaning ---

  test "downcases and collapses whitespace" do
    assert_equal "godfather part ii", normalize("  The   GODFATHER  Part II ").title
  end

  test "strips punctuation but keeps word boundaries" do
    assert_equal "dune part two", normalize("Dune: Part Two").title
    assert_equal "spider man no way home", normalize("Spider-Man: No Way Home").title
  end

  test "removes a leading article" do
    assert_equal "thing", normalize("The Thing").title
    assert_equal "quiet place", normalize("A Quiet Place").title
    assert_equal "american werewolf in london", normalize("An American Werewolf in London").title
  end

  test "keeps an article that is not leading" do
    assert_equal "shape of the water", normalize("The Shape of the Water").title
  end

  test "returns a blank title for a blank input rather than raising" do
    assert_equal "", normalize("").title
    assert_equal "", normalize(nil).title
  end

  # --- year extraction ---

  test "extracts a parenthesised year and removes it from the title" do
    result = normalize("VERTIGO (1958)")

    assert_equal "vertigo", result.title
    assert_equal 1958, result.year
  end

  test "extracts a year from square brackets" do
    assert_equal 1982, normalize("The Thing [1982]").year
  end

  test "does not treat a bare four digit number as a year" do
    # Review Focus 1: these are titles, not years.
    nineteen_seventeen = normalize("1917")
    assert_equal "1917", nineteen_seventeen.title
    assert_nil nineteen_seventeen.year

    odyssey = normalize("2001: A Space Odyssey")
    assert_equal "2001 a space odyssey", odyssey.title
    assert_nil odyssey.year
  end

  test "extracts a parenthesised year even when the title is also a number" do
    result = normalize("1917 (2019)")

    assert_equal "1917", result.title
    assert_equal 2019, result.year
  end

  test "ignores an implausible parenthesised year" do
    result = normalize("Some Film (1234)")

    assert_nil result.year
    assert_equal "some film 1234", result.title
  end

  # --- decoration tokens ---

  test "strips a 4K restoration and records the token" do
    result = normalize("VERTIGO (1958) – 4K Restoration")

    assert_equal "vertigo", result.title
    assert_equal 1958, result.year
    assert_equal [ "4K restoration" ], result.tokens
  end

  test "prefers the more specific 4K restoration token over bare 4K" do
    assert_equal [ "4K restoration" ], normalize("Heat 4K Restoration").tokens
    assert_equal [ "4K" ], normalize("Heat in 4K").tokens
  end

  test "strips an ordinal anniversary" do
    result = normalize("Vertigo 70th Anniversary")

    assert_equal "vertigo", result.title
    assert_equal [ "anniversary" ], result.tokens
  end

  test "strips a bare anniversary" do
    assert_equal [ "anniversary" ], normalize("Jaws Anniversary Screening").tokens
  end

  test "strips re-release in both spellings" do
    assert_equal [ "re-release" ], normalize("Heat (Re-Release)").tokens
    assert_equal [ "re-release" ], normalize("Heat Rerelease").tokens
  end

  test "strips format decorations" do
    assert_equal [ "70mm" ], normalize("Oppenheimer in 70mm").tokens
    assert_equal [ "70mm" ], normalize("Oppenheimer 70 mm").tokens
    assert_equal [ "IMAX" ], normalize("Dune IMAX").tokens
    assert_equal [ "Dolby" ], normalize("Wicked Dolby Atmos").tokens
  end

  test "strips accessibility and audience decorations" do
    assert_equal [ "subtitled" ], normalize("Anora Subtitled").tokens
    assert_equal [ "relaxed screening" ], normalize("Paddington Relaxed Screening").tokens
    assert_equal [ "parent & baby" ], normalize("Anora Parent & Baby").tokens
    assert_equal [ "parent & baby" ], normalize("Anora Parent and Baby").tokens
  end

  test "strips event decorations" do
    assert_equal [ "Q&A" ], normalize("Anora + Q&A with Sean Baker").tokens
    assert_equal [ "Q&A" ], normalize("Anora + Q & A").tokens
    assert_equal [ "preview" ], normalize("Wicked Preview").tokens
    assert_equal [ "single screening" ], normalize("Stalker Single Screening").tokens
  end

  test "strips cut and edition decorations" do
    assert_equal [ "director's cut" ], normalize("Blade Runner Director's Cut").tokens
    assert_equal [ "director's cut" ], normalize("Blade Runner Directors Cut").tokens
    assert_equal [ "extended edition" ], normalize("The Two Towers Extended Edition").tokens
  end

  test "records several tokens in declaration order" do
    result = normalize("Lawrence of Arabia (1962) – 4K Restoration in 70mm + Q&A")

    assert_equal "lawrence of arabia", result.title
    assert_equal 1962, result.year
    assert_equal [ "4K restoration", "70mm", "Q&A" ], result.tokens
  end

  test "deduplicates repeated tokens" do
    assert_equal [ "IMAX" ], normalize("Dune IMAX (IMAX)").tokens
  end

  test "strips trailing separators left behind by removal" do
    assert_equal "vertigo", normalize("Vertigo - 4K Restoration -").title
  end

  test "a title with no decorations yields no tokens" do
    assert_empty normalize("Anora").tokens
  end

  test "does not strip a decoration word that is part of a real title" do
    # "Preview" here is a standalone word, so stripping it is acceptable; but
    # a substring match must never fire.
    assert_equal "previewing the apocalypse", normalize("Previewing the Apocalypse").title
    assert_empty normalize("Previewing the Apocalypse").tokens
  end

  test "does not strip 'with' from real titles" do
    assert_equal "gone with the wind", normalize("Gone with the Wind").title
    assert_equal "interview with the vampire", normalize("Interview with the Vampire").title
    assert_equal "fire with fire", normalize("Fire with Fire").title
  end

  test "strips trailing guest list after separator" do
    result = normalize("Anora + Q&A with Sean Baker")

    assert_equal "anora", result.title
    assert_equal [ "Q&A" ], result.tokens
  end

  test "strips trailing guest list when Q&A token is present" do
    result = normalize("Anora Q&A with Sean Baker")

    assert_equal "anora", result.title
    assert_equal [ "Q&A" ], result.tokens
  end

  test "extracts the first plausible year when multiple are present" do
    result = normalize("Some Film (1999) (2020)")

    assert_equal 1999, result.year
    assert_equal "some film 2020", result.title
  end

  test "a title that is only decoration yields empty title" do
    result = normalize("IMAX")

    assert_equal "", result.title
    assert_equal [ "IMAX" ], result.tokens
  end
end
