require "application_system_test_case"

class FilmsSmokeTest < ApplicationSystemTestCase
  setup do
    show films(:vertigo), 6, 1
    browser_errors # reading them clears any from the test before
  end

  def browser_errors = page.driver.browser.logs.get(:browser).map(&:message)

  # aria-expanded is added by the page's JavaScript, so this waits for it to run.
  def assert_poster(title)
    assert_selector "a[aria-expanded=false]", text: title
  end

  test "By day shows a film's poster" do
    visit root_path
    assert_poster "Vertigo"
    assert_empty browser_errors
  end

  test "All films shows a film's poster" do
    visit films_path
    assert_poster "Vertigo"
    assert_empty browser_errors
  end
end
