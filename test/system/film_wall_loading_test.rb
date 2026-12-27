require "application_system_test_case"

class FilmWallLoadingTest < ApplicationSystemTestCase
  TIMES = { "Alien" => "17:00", "Hamlet" => "18:00", "Vertigo" => "19:00", "Zulu" => "20:00" }

  setup do
    show films(:alien), 6, 1, 17
    show films(:hamlet), 6, 1, 18
    show films(:vertigo), 6, 1, 19
    show Film.create!(title: "Zulu", year: 1964), 6, 1, 20
  end

  # In the wall's order, which is the order their times load in.
  def posters = all("a[aria-expanded]", count: 4)

  def path_of(poster) = URI(poster[:href]).request_uri

  # The films' times asked for, held or not.
  def asked_for = Replies.requests.grep(%r{\A/films/\d+})

  # A held reply shows nothing in the row, so this looks for the request at the server.
  def wait_until_asked_for(path)
    page.document.synchronize do
      raise Capybara::ExpectationNotMet, "#{path} wasn't asked for" if asked_for.exclude?(path)
    end
  end

  # Turbo marks a frame busy as it asks, until it has the reply.
  def assert_loading(count)
    assert_selector "turbo-frame[busy]", visible: :all, count: count
  end

  def assert_open(title)
    assert_selector "a[aria-expanded=true]", text: title
    assert_text TIMES[title]
  end

  # Opens the wall with every film's times held, once it has asked for the first two.
  def open_held_wall
    Replies.hold(%r{\A/films/})
    visit root_path
    posters.first(2).each { |poster| wait_until_asked_for path_of(poster) }
  end

  test "times are loaded before a poster is clicked, and only once" do
    visit root_path
    assert_selector ".film-times", visible: :all, count: 4
    assert_no_button "Close"

    click_link "Vertigo"
    assert_open "Vertigo"
    # Had the click asked for anything, it has arrived once nothing is loading.
    assert_loading 0
    assert_equal posters.map { |poster| path_of(poster) }.sort, asked_for.sort
  end

  test "only two films' times are loaded at once" do
    open_held_wall
    # All that load together are marked together, so a third would show by now.
    assert_loading 2
    assert_equal posters.first(2).map { |poster| path_of(poster) }.sort, asked_for.sort
  end

  test "a clicked poster doesn't wait for the times already loading" do
    open_held_wall
    third = posters[2]
    title = third.text
    third.click
    wait_until_asked_for path_of(third)
    assert_selector "a[aria-busy=true]", text: title
    assert_no_button "Close"

    # The others stay held.
    Replies.release(path_of(third))
    assert_open title
  end

  test "going back to a wall left while loading shows nothing waiting, and posters still open" do
    open_held_wall
    third = posters[2]
    title = third.text
    third.click
    assert_selector "a[aria-busy=true]", text: title

    click_link "Find cinemas"
    assert_selector "h1", text: "Find cinemas"
    # So what comes back can only be Turbo's copy of the wall, not a new one.
    Replies.fail("/")
    page.go_back
    assert_selector "h1", text: "What's on today"
    # A poster in Turbo's preview of a page is a plain link.
    assert_no_selector "html[data-turbo-preview]"
    assert_no_selector "a[aria-busy=true]"
    # Only the first two, loading ahead again.
    assert_loading 2

    click_link title
    Replies.release
    assert_open title
  end

  test "times cut off part way say so, and Try again opens them" do
    open_held_wall
    # Not asked for before the click, so it's the click's own request that fails.
    third = posters[2]
    title = third.text
    Replies.cut_off(path_of(third))
    third.click
    Replies.release

    assert_text "Couldn't load the times."
    assert_no_text TIMES[title]
    # The others have loaded, and this one waits to be tried again.
    assert_selector ".film-times", visible: :all, count: 3
    assert_loading 0
    assert_equal 1, asked_for.count(path_of(third))

    Replies.clear(path_of(third))
    click_button "Try again"
    assert_open title
    assert_no_text "Couldn't load the times."
  end

  test "clicking a poster whose times fail leads to the error page" do
    open_held_wall
    third = posters[2]
    path = path_of(third)
    Replies.fail(path)
    # Nothing but the click asks for the page it leads to.
    assert_current_path root_path
    assert_not_includes asked_for, path

    third.click
    Replies.release
    assert_text "500 Internal Server Error"
    assert_current_path path
  end
end
