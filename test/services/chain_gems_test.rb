require "test_helper"

class ChainGemsTest < ActiveSupport::TestCase
  Cinema = Struct.new(:name, :full_name)

  test "lists the five chains" do
    assert_equal %w[odeon vue cineworld everyman showcase], ChainGems.all.map(&:slug)
  end

  test "display names follow each chain" do
    cinema = Cinema.new("Hull", "Vue Hull")
    assert_equal "ODEON Hull", ChainGems.fetch("odeon").cinema_name.call(cinema)
    assert_equal "Vue Hull", ChainGems.fetch("vue").cinema_name.call(cinema)
  end

  test "each chain's film scheme" do
    schemes = ChainGems.all.to_h { |chain| [ chain.slug, chain.film_scheme ] }
    assert_equal({ "odeon" => "odeon", "vue" => "vue", "cineworld" => "cineworld",
                   "everyman" => "boxoffice", "showcase" => "boxoffice" }, schemes)
  end

  test "fetch raises for an unknown slug" do
    assert_raises(KeyError) { ChainGems.fetch("empire") }
  end

  test "a chain's scraper key is its slug" do
    assert_equal "vue", ChainGems.fetch("vue").scraper_key
  end
end
