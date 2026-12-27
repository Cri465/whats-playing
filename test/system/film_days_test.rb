require "application_system_test_case"

class FilmDaysTest < ApplicationSystemTestCase
  TIMES = { "Today" => "19:00", "Wed 2" => "20:00", "Sat 5 Jun" => "21:00" }

  setup do
    show film, 6, 1, 19
    show film, 6, 2, 20
    show film, 6, 5, 21
  end

  def film = films(:vertigo)

  def path_for(day) = days_film_path(film, day: day)

  # Opens the film's times on All films, where they show its first day.
  def open_panel
    visit films_path
    assert_selector "a[aria-expanded=false]", text: "Vertigo"
    click_link "Vertigo"
    assert_day "Today"
  end

  # Opens the film's own page, which shows its first day.
  def open_own_page
    visit days_film_path(film)
    wait_for_days_controller
    assert_day "Today"
  end

  def assert_marked(day)
    within "nav[aria-label=Days]" do
      assert_selector "a[aria-current=true]", count: 1
      assert_selector "a[aria-current=true]", exact_text: day
    end
  end

  # The day is marked, and its times and no others are shown, not faded.
  def assert_day(day)
    assert_marked day
    assert_text TIMES[day]
    TIMES.except(day).each_value { |time| assert_no_text time }
    assert_no_selector ".film-day[aria-busy=true]"
  end

  # The day is marked, and the times of the one before are faded until its own come.
  def assert_waiting(day, showing:)
    assert_marked day
    assert_selector ".film-day[aria-busy=true]", text: TIMES[showing]
  end

  # The words for screen readers, which are hidden from sight. If a day changes the
  # address, it does so at the same moment.
  def assert_read_out(words)
    assert_selector "[aria-live=polite]", visible: :all, exact_text: words
  end

  # Picks Wednesday, which has been made to fail, then puts it right.
  def assert_try_again_works
    click_link "Wed 2"
    assert_text "Couldn't load that day."
    assert_day "Today"

    Replies.clear(path_for("2027-06-02"))
    click_button "Try again"
    assert_day "Wed 2"
    assert_no_text "Couldn't load that day."
  end

  # Makes All films, and the film's own page on its first two days, long enough to scroll.
  def show_plenty
    12.times { |number| show Film.create!(title: "Film #{number}", year: 2000), 6, 1 }
    100.times do |number|
      show film, 6, 1, 19, screen_name: "Screen #{number}"
      show film, 6, 2, 20, screen_name: "Screen #{number}"
    end
  end

  def scroll_down
    execute_script "scrollTo(0, 600)"
    assert_scrolled_by 600
  end

  # Turbo shows a page, then scrolls it, so this waits.
  def assert_scrolled_by(distance)
    page.document.synchronize do
      scrolled = evaluate_script("scrollY")
      raise Capybara::ExpectationNotMet, "The page is scrolled down by #{scrolled}" unless scrolled == distance
    end
  end

  # By script, as the browser driver would scroll up to the link before clicking it.
  def click_in_place(link) = find_link(link).execute_script("this.click()")

  test "picking a day on All films shows its times and marks it, and the address stays" do
    open_panel
    click_link "Wed 2"

    assert_day "Wed 2"
    assert_read_out "Wednesday 2 June"
    assert_current_path films_path
  end

  test "the last day picked is shown, even if one picked before is answered later" do
    open_panel
    execute_script <<~JS
      window.daysShown = []
      addEventListener("turbo:frame-render", ({ target }) => daysShown.push(target.querySelector("h3").textContent))
    JS
    Replies.hold(path_for("2027-06-02"))
    click_link "Wed 2"
    wait_until_asked_for path_for("2027-06-02")
    click_link "Sat 5 Jun"
    assert_day "Sat 5 Jun"

    Replies.release
    page.server.wait_for_pending_requests
    # Asked for after Wednesday was answered, so once this shows, Wednesday would have.
    click_link "Today"
    assert_day "Today"
    # Turbo adds a day to the list a little after its times show, as this is filled in.
    assert_read_out "Today"
    assert_equal [ "Saturday 5 June", "Today" ], evaluate_script("window.daysShown")
  end

  test "a day picked as another is being put in place still comes" do
    open_panel
    Replies.hold(path_for("2027-06-05"))
    # Turbo says this once it has all of Wednesday's times, just before they show.
    execute_script <<~JS, find_link("Sat 5 Jun")
      const saturday = arguments[0]
      addEventListener("turbo:before-frame-render", () => saturday.click(), { once: true })
    JS
    click_link "Wed 2"
    assert_waiting "Sat 5 Jun", showing: "Wed 2"

    Replies.release
    assert_day "Sat 5 Jun"
  end

  test "shutting the times while a day is loading, then opening them, shows the first day" do
    open_panel
    Replies.hold(path_for("2027-06-02"))
    click_link "Wed 2"
    assert_waiting "Wed 2", showing: "Today"

    click_button "Close"
    assert_no_text TIMES["Today"]
    click_link "Vertigo"
    assert_day "Today"
  end

  test "a day that fails says so, and Try again shows it" do
    open_panel
    Replies.fail(path_for("2027-06-02"))
    assert_try_again_works
  end

  test "a page without the day says so on the wall, where only the day has failed" do
    open_panel
    Replies.fail(path_for("2027-06-02"), status: 200)
    click_link "Wed 2"
    assert_text "Couldn't load that day."
    assert_no_text "Couldn't load the times."
    assert_button "Close"
    assert_current_path films_path

    assert_try_again_works
  end

  test "a page without the day says so on the film's own page too" do
    open_own_page
    Replies.fail(path_for("2027-06-02"), status: 200)
    assert_try_again_works
    assert_current_path path_for("2027-06-02")
  end

  test "a day cut off part way says so, and Try again shows it" do
    open_panel
    Replies.cut_off(path_for("2027-06-02"))
    assert_try_again_works
  end

  test "on a phone, a day can be picked" do
    use_phone_screen
    open_panel
    assert_equal 390, evaluate_script("window.innerWidth")
    click_link "Sat 5 Jun"

    assert_day "Sat 5 Jun"
  end

  test "on the film's own page the day picked goes in the address, so reloading keeps it" do
    open_own_page
    click_link "Wed 2"
    assert_day "Wed 2"
    assert_current_path path_for("2027-06-02")

    page.refresh
    assert_day "Wed 2"
    assert_current_path path_for("2027-06-02")
  end

  test "going from the film's own page to All films and back keeps the day picked" do
    open_own_page
    click_link "Wed 2"
    assert_day "Wed 2"
    assert_current_path path_for("2027-06-02")

    click_link "All films"
    assert_selector "h1", text: "All films"
    # So what comes back can only be Turbo's copy of the page, kept for this address.
    Replies.fail(path_for("2027-06-02"))
    page.go_back
    assert_selector "h1", text: "Vertigo"
    assert_no_selector "html[data-turbo-preview]"
    assert_day "Wed 2"
    assert_current_path path_for("2027-06-02")
  end

  test "after picking a day and scrolling down, the next page opens at the top" do
    show_plenty
    use_phone_screen
    open_own_page
    click_link "Wed 2"
    assert_day "Wed 2"
    assert_current_path path_for("2027-06-02")

    scroll_down
    click_in_place "All films"
    assert_selector "h1", text: "All films"
    assert_operator evaluate_script("document.documentElement.scrollHeight - innerHeight"), :>, 600
    assert_scrolled_by 0
  end

  test "after scrolling down and picking a day, going to All films and back returns to the same place" do
    show_plenty
    use_phone_screen
    open_own_page
    # Not after picking the day, or Turbo would note the place again and hide it being lost.
    scroll_down
    click_in_place "Wed 2"
    assert_current_path path_for("2027-06-02")
    assert_scrolled_by 600

    click_in_place "All films"
    assert_selector "h1", text: "All films"
    assert_scrolled_by 0
    page.go_back
    assert_selector "h1", text: "Vertigo"
    assert_scrolled_by 600
    assert_day "Wed 2"
  end
end
