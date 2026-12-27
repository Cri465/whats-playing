require "application_system_test_case"

# Signed out, in another tab say, while a page of films is open.
class FilmsSignedOutTest < ApplicationSystemTestCase
  include FilmWallSteps

  TIMES = { "Alien" => "16:00", "Hamlet" => "17:00", "Vertigo" => "18:00", "Yojimbo" => "19:00", "Zulu" => "20:00" }

  setup do
    show films(:alien), 6, 1, 16
    show films(:hamlet), 6, 1, 17
    show films(:vertigo), 6, 1, 18
    show Film.create!(title: "Yojimbo", year: 1961), 6, 1, 19
    show Film.create!(title: "Zulu", year: 1964), 6, 1, 20
  end

  # The setup's sign_in works once, on the first request, so visit a page before this.
  def lose_session = page.driver.browser.manage.delete_all_cookies

  # Opens the wall with every film's times held, and signs out once it has asked for
  # the first two. Those were asked for while signed in, so they still load. The next
  # two weren't, and stay held.
  def open_wall_and_lose_session
    Replies.hold(%r{\A/films/})
    visit root_path
    paths = posters(5).map { |poster| path_of(poster) }
    paths.first(2).each { |path| wait_until_asked_for path }
    lose_session
    paths.first(2).each { |path| Replies.release(path) }
    assert_selector ".film-times", visible: :all, count: 2
    paths[2, 2].each { |path| wait_until_asked_for path }
  end

  def assert_told_to_follow
    assert_text "Follow a cinema to see its times."
    assert_link "Follow a cinema"
  end

  test "times loaded before being signed out still open, and other posters say to follow a cinema" do
    open_wall_and_lose_session
    Replies.release
    first, last = posters(5).values_at(0, 4).map(&:text)
    click_link first
    assert_selector "a[aria-expanded=true]", text: first
    assert_text TIMES[first]

    click_link last
    assert_selector "a[aria-expanded=true]", text: last
    assert_told_to_follow
    assert_no_text TIMES[last]
    assert_current_path root_path

    click_link "Follow a cinema"
    assert_selector "h1", text: "Find cinemas"
  end

  test "times that arrive after signing out don't sign the person back in" do
    # The first two films' times arrive after signing out. The next two stay held,
    # so that no signed-out reply can replace a session brought back.
    open_wall_and_lose_session
    visit cinemas_path
    assert_link "Sign in"
    assert_no_button "Sign out"
  end

  test "picking a day on a film's own page while signed out says to follow a cinema" do
    film = films(:alien)
    show film, 6, 2
    visit days_film_path(film)
    wait_for_days_controller
    lose_session

    click_link "Wed 2"
    assert_told_to_follow
    assert_no_selector ".film-day[aria-busy=true]"
    assert_current_path days_film_path(film)
  end

  test "picking a day under a poster while signed out says to follow a cinema" do
    show films(:vertigo), 6, 2
    visit films_path
    # Once every film's times have loaded, only the day is asked for signed out.
    assert_selector ".film-times", visible: :all, count: 5
    click_link "Vertigo"
    assert_text TIMES["Vertigo"]
    lose_session

    click_link "Wed 2"
    assert_told_to_follow
    assert_no_text TIMES["Vertigo"]
    assert_current_path films_path
  end
end
