require "application_system_test_case"

class FilmWallOpenTest < ApplicationSystemTestCase
  setup do
    show films(:vertigo), 6, 1, 19
    show films(:alien), 6, 1, 20
  end

  # aria-expanded is added by the page's JavaScript, so this waits for it to run.
  def open_wall(path = root_path)
    visit path
    assert_selector "a[aria-expanded=false]", count: 2
  end

  def assert_open(title, time)
    assert_selector "a[aria-expanded=true]", text: title
    assert_text time
  end

  def assert_nothing_open
    assert_selector "a[aria-expanded=false]", count: 2
    assert_no_button "Close"
  end

  # The open row, which is the one with the Close button.
  def row = find_button("Close").find(:xpath, "..")

  def box(element) = element.evaluate_script("this.getBoundingClientRect().toJSON()")

  test "clicking a poster shows its times in a row under it" do
    open_wall
    click_link "Vertigo"

    assert_open "Vertigo", "19:00"
    assert_no_text "20:00"
    assert_operator box(row)["top"], :>=, box(find_link("Vertigo"))["bottom"]
    assert_current_path root_path
  end

  test "clicking an open poster again shuts it" do
    open_wall
    click_link "Vertigo"
    assert_open "Vertigo", "19:00"

    click_link "Vertigo"
    assert_nothing_open
    assert_no_text "19:00"
  end

  test "Close shuts the row and puts the focus back on its poster" do
    open_wall
    click_link "Vertigo"
    assert_open "Vertigo", "19:00"

    click_button "Close"
    assert_nothing_open
    assert_selector "a:focus", text: "Vertigo"
  end

  test "clicking another poster shuts the first" do
    open_wall
    click_link "Vertigo"
    assert_open "Vertigo", "19:00"

    click_link "Alien"
    assert_open "Alien", "20:00"
    assert_selector "a[aria-expanded=false]", text: "Vertigo"
    assert_no_text "19:00"
    assert_button "Close", count: 1
  end

  test "a poster on All films shows its times too" do
    open_wall films_path
    click_link "Vertigo"

    assert_open "Vertigo", "19:00"
    assert_current_path films_path
    click_button "Close"
    assert_nothing_open
  end

  test "going to another page and back shows the wall with nothing open" do
    open_wall
    click_link "Vertigo"
    assert_open "Vertigo", "19:00"

    click_link "Find cinemas"
    assert_selector "h1", text: "Find cinemas"
    # So what comes back can only be Turbo's copy of the wall, not a new one.
    Replies.fail("/")
    page.go_back

    assert_selector "h1", text: "What's on today"
    # A poster in Turbo's preview of a page is a plain link.
    assert_no_selector "html[data-turbo-preview]"
    assert_nothing_open
    click_link "Vertigo"
    assert_open "Vertigo", "19:00"
  end

  test "on a phone, the row a poster opens is scrolled into view" do
    # A headless window can't be made this narrow.
    page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: 390, height: 844, deviceScaleFactor: 1, mobile: false)
    open_wall
    assert_equal 390, evaluate_script("window.innerWidth")
    click_link "Vertigo"
    assert_open "Vertigo", "19:00"

    # The scroll is smooth, so this waits for it. A pixel over is rounding.
    page.document.synchronize do
      top, bottom = box(row).values_at("top", "bottom")
      raise Capybara::ExpectationNotMet, "The row is at #{top} to #{bottom}" unless top >= 0 && bottom <= 845
    end
  ensure
    page.driver.browser.execute_cdp("Emulation.clearDeviceMetricsOverride")
  end
end
