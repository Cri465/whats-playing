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
end
