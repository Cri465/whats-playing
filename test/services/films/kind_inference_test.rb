require "test_helper"

class Films::KindInferenceTest < ActiveSupport::TestCase
  SHOWING = Date.new(2026, 6, 15)

  def kind(year: 2026, tokens: [], date: SHOWING, **options)
    Films::KindInference.call(film: Film.new(title: "X", year: year), tokens: tokens, showing_date: date, **options)
  end

  test "no tokens and a current film is wide" do
    assert_equal "wide", kind(year: 2026)
  end

  test "last year's film is wide" do
    assert_equal "wide", kind(year: 2025)
  end

  test "a film two years old is re_release" do
    assert_equal "re_release", kind(year: 2024)
  end

  test "the showing's year decides, not today's" do
    assert_equal "wide", kind(year: 2010, date: Date.new(2011, 1, 1))
    assert_equal "re_release", kind(year: 2010, date: Date.new(2012, 1, 1))
  end

  test "an unknown year is wide" do
    assert_equal "wide", kind(year: nil)
  end

  test "each token gives its kind" do
    { "Q&A" => "special", "relaxed screening" => "special", "parent & baby" => "special",
      "single screening" => "special", "preview" => "preview", "4K restoration" => "re_release",
      "remastered" => "re_release", "anniversary" => "re_release", "re-release" => "re_release",
      "director's cut" => "re_release", "extended edition" => "re_release" }.each do |token, expected|
      assert_equal expected, kind(tokens: [ token ]), token
    end
  end

  test "Q&A beats 4K restoration" do
    assert_equal "special", kind(tokens: [ "4K restoration", "Q&A" ])
  end

  test "preview beats an old year" do
    assert_equal "preview", kind(year: 1958, tokens: [ "preview" ])
  end

  test "a re-release token beats a current year" do
    assert_equal "re_release", kind(year: 2026, tokens: [ "remastered" ])
  end

  test "formats never decide the kind" do
    %w[70mm IMAX Dolby 4K subtitled].each do |token|
      assert_equal "wide", kind(year: 2026, tokens: [ token ]), token
      assert_equal "re_release", kind(year: 1958, tokens: [ token ]), token
    end
  end

  test "ongoing_wide keeps an old film wide" do
    assert_equal "wide", kind(year: 2024, ongoing_wide: true)
  end

  test "ongoing_wide does not override a re-release token" do
    assert_equal "re_release", kind(year: 2024, tokens: [ "re-release" ], ongoing_wide: true)
    assert_equal "re_release", kind(year: 2024, tokens: [ "4K restoration" ], ongoing_wide: true)
  end

  test "ongoing_wide does not override Q&A or preview" do
    assert_equal "special", kind(year: 2024, tokens: [ "Q&A" ], ongoing_wide: true)
    assert_equal "preview", kind(year: 2024, tokens: [ "preview" ], ongoing_wide: true)
  end

  test "ongoing_wide defaults to false" do
    assert_equal "re_release", kind(year: 2024)
    assert_equal "re_release", kind(year: 2024, ongoing_wide: false)
  end
end
