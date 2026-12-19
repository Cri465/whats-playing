require "test_helper"

class Films::TitleNormalizerTest < ActiveSupport::TestCase
  def title(raw) = Films::TitleNormalizer.call(raw).title

  test "cleans titles" do
    {
      "  The   GODFATHER  Part II " => "godfather part ii",
      "Spider-Man: No Way Home" => "spider man no way home",
      "An American Werewolf in London" => "american werewolf in london",
      "Amélie" => "amelie",
      "" => "",
      nil => ""
    }.each do |raw, expected|
      assert_equal expected, title(raw), raw.inspect
    end
  end

  test "folds letters that have no accent to strip" do
    assert_equal "o ae oe ss l", title("Ø Æ Œ ß Ł")
  end

  test "keeps non-latin titles" do
    assert_not_empty title("七人の侍")
  end

  test "drops only one leading article" do
    assert_equal "the thing", title("The The Thing")
    assert_equal "the", title("The")
  end

  test "result has a title, a year and tokens" do
    result = Films::TitleNormalizer.call("Heat")
    assert_equal "heat", result.title
    assert_nil result.year
    assert_equal [], result.tokens
  end

  test "takes a bracketed year" do
    {
      "VERTIGO (1958)" => [ "vertigo", 1958 ],
      "The Thing [1982]" => [ "thing", 1982 ],
      "1917" => [ "1917", nil ],
      "1917 (2019)" => [ "1917", 2019 ],
      "2001: A Space Odyssey" => [ "2001 a space odyssey", nil ],
      "Some Film (1234)" => [ "some film 1234", nil ],
      "Some Film (1999) (2020)" => [ "some film 2020", 1999 ]
    }.each do |raw, expected|
      result = Films::TitleNormalizer.call(raw)
      assert_equal expected, [ result.title, result.year ], raw
    end
  end

  test "the year range is 1888 to two years from now, worked out on each call" do
    this_year = Date.current.year
    assert_equal 1888, Films::TitleNormalizer.call("Roundhay Garden Scene (1888)").year
    assert_nil Films::TitleNormalizer.call("Too Early (1887)").year
    assert_equal this_year + 2, Films::TitleNormalizer.call("Soon (#{this_year + 2})").year
    assert_nil Films::TitleNormalizer.call("Too Late (#{this_year + 3})").year

    travel_to Date.new(2030, 6, 1) do
      assert_equal 2032, Films::TitleNormalizer.call("Later (2032)").year
      assert_nil Films::TitleNormalizer.call("Later (2033)").year
    end
  end

  def tokens(raw) = Films::TitleNormalizer.call(raw).tokens

  test "takes decorations off the title" do
    {
      "VERTIGO (1958) – 4K Restoration" => [ "vertigo", [ "4K restoration" ] ],
      "Heat in 4K" => [ "heat", [ "4K" ] ],
      "Vertigo 70th Anniversary" => [ "vertigo", [ "anniversary" ] ],
      "Jaws Anniversary Screening" => [ "jaws", [ "anniversary" ] ],
      "Blade Runner Director’s Cut" => [ "blade runner", [ "director's cut" ] ],
      "Dune IMAX (IMAX)" => [ "dune", [ "IMAX" ] ],
      "Lawrence of Arabia (1962) – 4K Restoration in 70mm + Q&A" =>
        [ "lawrence of arabia", [ "4K restoration", "70mm", "Q&A" ] ],
      "Previewing the Apocalypse" => [ "previewing the apocalypse", [] ],
      "Anniversary (2025)" => [ "anniversary", [] ]
    }.each do |raw, expected|
      result = Films::TitleNormalizer.call(raw)
      assert_equal expected, [ result.title, result.tokens ], raw
    end
  end

  test "recognises every decoration" do
    {
      "Heat 4K Restoration" => "4K restoration",
      "Heat 4K" => "4K",
      "Heat Remastered" => "remastered",
      "Heat 25th Anniversary" => "anniversary",
      "Heat Re-release" => "re-release",
      "Heat Director's Cut" => "director's cut",
      "Heat Extended Edition" => "extended edition",
      "Heat 70mm" => "70mm",
      "Heat IMAX" => "IMAX",
      "Heat Dolby" => "Dolby",
      "Heat Single Screening" => "single screening",
      "Heat Subtitled" => "subtitled",
      "Heat Relaxed Screening" => "relaxed screening",
      "Heat Parent & Baby" => "parent & baby",
      "Heat Q&A" => "Q&A",
      "Heat Preview" => "preview"
    }.each do |raw, token|
      result = Films::TitleNormalizer.call(raw)
      assert_equal [ "heat", [ token ] ], [ result.title, result.tokens ], raw
    end
  end

  test "accepts the spelling variants" do
    {
      "Heat Director's Cut" => "director's cut",
      "Heat Directors Cut" => "director's cut",
      "Heat in 4K Restoration" => "4K restoration",
      "Heat in 70mm" => "70mm",
      "Heat 70 mm" => "70mm",
      "Heat in IMAX" => "IMAX",
      "Heat in Dolby" => "Dolby",
      "Heat Dolby Atmos" => "Dolby",
      "Heat in Dolby Atmos" => "Dolby",
      "Heat Rerelease" => "re-release",
      "Heat Parent and Baby" => "parent & baby",
      "Heat Q & A" => "Q&A"
    }.each do |raw, token|
      result = Films::TitleNormalizer.call(raw)
      assert_equal [ "heat", [ token ] ], [ result.title, result.tokens ], raw
    end
  end

  test "drops the plain word screening without a token" do
    assert_equal [ "heat", [] ], [ title("Heat Screening"), tokens("Heat Screening") ]
    assert_equal [ "heat", [] ], [ title("Heat Screenings"), tokens("Heat Screenings") ]
  end

  test "prefers the specific decoration to the general one it contains" do
    assert_equal [ "4K restoration" ], tokens("Heat 4K Restoration")
    assert_equal [ "single screening" ], tokens("Heat Single Screening")
    assert_equal [ "relaxed screening" ], tokens("Heat Relaxed Screening")
  end

  test "returns tokens in a fixed order without repeats" do
    assert_equal [ "4K", "IMAX", "preview" ], tokens("Heat Preview IMAX 4K IMAX")
  end

  test "keeps the decorations when nothing else would be left" do
    result = Films::TitleNormalizer.call("IMAX")
    assert_equal "imax", result.title
    assert_equal [], result.tokens

    result = Films::TitleNormalizer.call("4K Restoration (1999)")
    assert_equal "4k restoration", result.title
    assert_equal 1999, result.year
    assert_equal [], result.tokens
  end

  test "strips a guest list" do
    {
      "Anora + Q&A with Sean Baker" => "anora",
      "Anora Q&A with Sean Baker" => "anora",
      "Anora + with Sean Baker" => "anora",
      "Anora - with Sean Baker" => "anora",
      "Anora – with Sean Baker" => "anora",
      "Anora — with Sean Baker" => "anora",
      "Anora: with Sean Baker" => "anora",
      "Gone with the Wind" => "gone with the wind",
      "Gone with the Wind + Q&A" => "gone with the wind",
      "Interview with the Vampire" => "interview with the vampire"
    }.each do |raw, expected|
      assert_equal expected, title(raw), raw
    end
  end

  test "a stripped guest list still reports the Q&A" do
    assert_equal [ "Q&A" ], tokens("Anora Q&A with Sean Baker")
    assert_equal [], tokens("Anora + with Sean Baker")
  end

  test "keeps preview and anniversary when a title word follows" do
    {
      "The Anniversary Party" => [ "anniversary party", [] ],
      "The Preview Murders" => [ "preview murders", [] ],
      "The Anniversary" => [ "anniversary", [] ],
      "Preview: Wicked" => [ "wicked", [ "preview" ] ],
      "Wicked Preview Screening" => [ "wicked", [ "preview" ] ],
      "Jaws Anniversary Relaxed Screening" => [ "jaws", [ "anniversary", "relaxed screening" ] ],
      "Vertigo 70th Anniversary Edition" => [ "vertigo edition", [ "anniversary" ] ]
    }.each do |raw, expected|
      result = Films::TitleNormalizer.call(raw)
      assert_equal expected, [ result.title, result.tokens ], raw
    end
  end

  test "a comma does not start a guest list" do
    assert_equal "to sir with love", title("To Sir, with Love")
    assert_equal "anora", title("Anora + with Sean Baker")
  end
end
