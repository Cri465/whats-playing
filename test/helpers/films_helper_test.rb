require "test_helper"

class FilmsHelperTest < ActionView::TestCase
  test "format_label rewords the formats people know by another name" do
    assert_equal "Subtitled", format_label("subtitled")
    assert_equal "Relaxed", format_label("relaxed screening")
    assert_equal "Parent & baby", format_label("parent & baby")
    [ "3D", "iSense", "IMAX", "4DX", "Q&A", "preview" ].each { |format| assert_equal format, format_label(format) }
  end

  test "audio described reads AD, with its full name for screen readers" do
    label = Nokogiri::HTML.fragment(format_label("audio described"))
    assert_equal "AD", label.at_css("[aria-hidden=true]").text
    assert_equal "Audio described", label.at_css(".visually-hidden").text
  end

  test "a film's tile colour goes by its id, starting again after the last" do
    assert_equal 14, FilmsHelper::TILE_COLOURS.uniq.size
    assert_equal "--tile: #1f3d36", tile_style(Film.new(id: 14))
    assert_equal "--tile: #7a2e12", tile_style(Film.new(id: 15))
    assert_equal "--tile: #5c3a24", tile_style(Film.new(id: 27))
  end

  test "white text has a contrast of at least 4.5:1 on every tile colour" do
    FilmsHelper::TILE_COLOURS.each do |colour|
      red, green, blue = colour.scan(/\h\h/).map do |part|
        value = part.hex / 255.0
        value <= 0.04045 ? value / 12.92 : ((value + 0.055) / 1.055)**2.4
      end
      assert_operator 1.05 / (0.2126 * red + 0.7152 * green + 0.0722 * blue + 0.05), :>=, 4.5, colour
    end
  end

  test "a format from a chain is escaped" do
    assert_equal "&lt;b&gt;", ERB::Util.html_escape(format_label("<b>"))
  end
end
