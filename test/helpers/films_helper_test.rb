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

  test "a format from a chain is escaped" do
    assert_equal "&lt;b&gt;", ERB::Util.html_escape(format_label("<b>"))
  end
end
