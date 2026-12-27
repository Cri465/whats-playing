require "application_system_test_case"

class FilmsSignedOutTest < ApplicationSystemTestCase
  TIMES = { "Alien" => "16:00", "Hamlet" => "17:00", "Vertigo" => "18:00", "Yojimbo" => "19:00", "Zulu" => "20:00" }

  setup do
    show films(:alien), 6, 1, 16
    show films(:hamlet), 6, 1, 17
    show films(:vertigo), 6, 1, 18
    show Film.create!(title: "Yojimbo", year: 1961), 6, 1, 19
    show Film.create!(title: "Zulu", year: 1964), 6, 1, 20
  end

  # In the wall's order, which is the order their times load in.
  def posters = all("a[aria-expanded]", count: 5)

  def path_of(poster) = URI(poster[:href]).request_uri

  # The films' times asked for, held or not.
  def asked_for = Replies.requests.grep(%r{\A/films/\d+})

  # A held reply shows nothing on the page, so this looks for the request at the server.
  def wait_until_asked_for(path)
    page.document.synchronize do
      raise Capybara::ExpectationNotMet, "#{path} wasn't asked for" if asked_for.exclude?(path)
    end
  end

  # Turbo marks a frame busy as it asks, until it has the reply.
  def assert_loading(count)
    assert_selector "turbo-frame[busy]", visible: :all, count: count
  end

  # The setup's sign_in works once, on the first request, so visit a page before this.
  def lose_session = page.driver.browser.manage.delete_all_cookies

  # Opens the wall with every film's times held, and signs out once it has asked for
  # the first two. Those were asked for while signed in, so they still load. The next
  # two weren't, and stay held.
  def open_wall_and_lose_session
    Replies.hold(%r{\A/films/})
    visit root_path
    paths = posters.map { |poster| path_of(poster) }
    paths.first(2).each { |path| wait_until_asked_for path }
    lose_session
    paths.first(2).each { |path| Replies.release(path) }
    assert_selector ".film-times", visible: :all, count: 2
    paths[2, 2].each { |path| wait_until_asked_for path }
  end

  # Refuses the third film's times, then the fourth's.
  def refuse_loading_ahead
    Replies.release(path_of(posters[2]))
    assert_loading 1
    Replies.release
    # The wall takes a refused frame's address away as it picks what to load next, so
    # with none left waiting it has asked for all it's going to.
    assert_no_selector "turbo-frame[src]:empty", visible: :all
  end

  # Nothing on a film's own page shows when its JavaScript has started.
  def wait_for_days_controller
    page.document.synchronize do
      started = evaluate_script(<<~JS)
        !!window.Stimulus?.getControllerForElementAndIdentifier(document.querySelector("[data-controller=film-days]"), "film-days")
      JS
      raise Capybara::ExpectationNotMet, "The film's days haven't started" unless started
    end
  end

  def assert_sign_in_page
    assert_current_path new_user_session_path
    assert_field "Password"
  end

  def sign_in_as_sam
    fill_in "Email", with: "sam@example.com"
    fill_in "Password", with: "password123"
    click_button "Log in"
  end

  def assert_times_page(title, path)
    assert_selector "h1", text: title
    assert_text TIMES[title]
    assert_current_path path
  end

  test "being signed out leaves the wall as it is, and it asks for no more times" do
    open_wall_and_lose_session
    refuse_loading_ahead
    assert_equal posters.first(4).map { |poster| path_of(poster) }.sort, asked_for.sort

    assert_current_path root_path
    title = posters.first.text
    click_link title
    assert_selector "a[aria-expanded=true]", text: title
    assert_text TIMES[title]
  end

  test "clicking a poster while signed out leads to signing in, then to its film's times" do
    open_wall_and_lose_session
    refuse_loading_ahead
    # Not the last one refused.
    third = posters[2]
    title, path = third.text, path_of(third)
    third.click
    assert_sign_in_page

    sign_in_as_sam
    assert_times_page title, path
  end

  test "signing in leads to the film clicked, not to others that were loading" do
    open_wall_and_lose_session
    fifth = posters[4]
    title, path = fifth.text, path_of(fifth)
    fifth.click
    wait_until_asked_for path
    # The others are given up, or one refused after this would be led to instead.
    assert_loading 1

    Replies.release
    assert_sign_in_page
    sign_in_as_sam
    assert_times_page title, path
  end

  test "times that arrive after signing out don't sign the person back in" do
    # The first two films' times arrive after signing out. The next two stay held, as
    # being refused would replace the session and hide one brought back.
    open_wall_and_lose_session
    visit cinemas_path
    assert_sign_in_page
  end

  test "picking a day on a film's own page while signed out leads to signing in" do
    film = films(:alien)
    show film, 6, 2
    visit days_film_path(film)
    wait_for_days_controller
    lose_session

    click_link "Wed 2"
    assert_sign_in_page
  end
end
