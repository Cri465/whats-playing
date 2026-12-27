require "application_system_test_case"

class FilmWallLoadingTest < ApplicationSystemTestCase
  include FilmWallSteps

  TIMES = { "Alien" => "17:00", "Hamlet" => "18:00", "Vertigo" => "19:00", "Zulu" => "20:00" }

  setup do
    show films(:alien), 6, 1, 17
    show films(:hamlet), 6, 1, 18
    show films(:vertigo), 6, 1, 19
    show Film.create!(title: "Zulu", year: 1964), 6, 1, 20
  end

  def assert_open(title)
    assert_selector "a[aria-expanded=true]", text: title
    assert_text TIMES[title]
  end

  # Opens the wall with every film's times held, once it has asked for the first two.
  def open_held_wall
    Replies.hold(%r{\A/films/})
    visit root_path
    posters(4).first(2).each { |poster| wait_until_asked_for path_of(poster) }
  end

  test "times are loaded before a poster is clicked, and only once" do
    visit root_path
    assert_selector ".film-times", visible: :all, count: 4
    assert_no_button "Close"

    click_link "Vertigo"
    assert_open "Vertigo"
    # Had the click asked for anything, it has arrived once nothing is loading.
    assert_loading 0
    assert_equal posters(4).map { |poster| path_of(poster) }.sort, asked_for.sort
  end

  test "only two films' times are loaded at once" do
    open_held_wall
    # All that load together are marked together, so a third would show by now.
    assert_loading 2
    assert_equal posters(4).first(2).map { |poster| path_of(poster) }.sort, asked_for.sort
  end

  test "a clicked poster doesn't wait for the times already loading" do
    open_held_wall
    third = posters(4)[2]
    title = third.text
    third.click
    wait_until_asked_for path_of(third)
    assert_selector "a[aria-busy=true]", text: title
    assert_no_button "Close"
    # The others are given up until it's answered, and stay held.
    assert_loading 1

    Replies.release(path_of(third))
    assert_open title
  end

  test "going back to a wall left while loading shows nothing waiting, and posters still open" do
    open_held_wall
    third = posters(4)[2]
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
    third = posters(4)[2]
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

  { "an error" => 500, "a page without the times" => 200 }.each do |reply, status|
    test "a clicked poster answered with #{reply} says so, and Try again opens its times" do
      open_held_wall
      # Not asked for before the click, so it's the click's own request that fails.
      third = posters(4)[2]
      title, path = third.text, path_of(third)
      Replies.fail(path, status: status)
      third.click
      Replies.release

      assert_text "Couldn't load the times."
      assert_current_path root_path
      assert_selector "a[aria-expanded=true]", text: title

      Replies.clear(path)
      click_button "Try again"
      assert_open title
      assert_no_text "Couldn't load the times."
    end

    test "#{reply} before a click says nothing and stops loading ahead, and a click loads the times" do
      Replies.hold(%r{\A/films/})
      Replies.fail(%r{\A/films/}, status: status)
      visit root_path
      title, paths = posters(4).first.text, posters(4).first(2).map { |poster| path_of(poster) }
      paths.each { |path| wait_until_asked_for path }
      Replies.release
      # The wall takes a failed frame's address away as it picks what to load next.
      assert_no_selector "turbo-frame[src]:empty", visible: :all
      assert_equal paths.sort, asked_for.sort
      assert_no_text "Couldn't load the times."

      Replies.clear(%r{\A/films/})
      click_link title
      assert_open title
    end
  end
end
