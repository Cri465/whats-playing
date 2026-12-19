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
end
