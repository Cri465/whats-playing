require "test_helper"

# The four films pages for whoever is looking, with an account or without.
class FilmsForEveryoneTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup do
    travel_to Time.zone.local(2027, 6, 1, 12)
    # The fixture showing's time depends on when the fixtures were loaded.
    Showing.delete_all
    @odeon, @film = cinemas(:odeon_hull), films(:vertigo)
    Showing.create!(release: releases(:vertigo_rerelease), cinema: @odeon, starts_at: Time.zone.local(2027, 6, 1, 19))
    @walls = [ "/", "/films" ]
    @own_pages = [ "/films/#{@film.id}", "/films/#{@film.id}/days" ]
  end

  def follow_as_guest(cinema = @odeon)
    post cinema_follow_path(cinema)
    assert_nil controller.current_user
  end

  # The wall's request for a film's times.
  def in_wall = { "Turbo-Frame" => "film_#{@film.id}_times" }

  def assert_films_shown
    @walls.each do |path|
      get path
      assert_response :success, path
      assert_select ".film-card__title", { text: "Vertigo", count: 1 }, path
      assert_select "main form", { count: 0 }, path
    end
    @own_pages.product([ {}, in_wall ]).each do |path, headers|
      get path, headers: headers
      assert_response :success, path
      assert_select "turbo-frame .showtime__time", { text: "19:00", count: 1 }, path
      assert_select ".film-times__empty", { count: 0 }, path
    end
  end

  def assert_told_to_follow
    @walls.each do |path|
      get path
      assert_response :success, path
      assert_select "main p", { text: "Find cinemas near you and follow them to see what's on.", count: 1 }, path
      assert_select "main form[action='/cinemas'][method=get][data-controller=location]", { count: 1 }, path do
        assert_select "input[name=q]:not([value]), input[name=q][value='']", { count: 1 }, path
        assert_select "input[name=radius][value='10']", { count: 1 }, path
        assert_select "button[data-action='location#locate']", { text: "Use my location" }, path
      end
      assert_select "[data-controller=map]", { count: 0 }, path
      assert_no_match(/click the map/, response.body, path)
      assert_select ".film-wall, .wall-page__empty, nav.filters, nav.switch", { count: 0 }, path
    end
    @own_pages.product([ {}, in_wall ]).each do |path, headers|
      get path, headers: headers
      assert_response :success, path
      assert_select "turbo-frame .film-times__empty", { text: "Follow a cinema to see its times.", count: 1 }, path
      assert_select "turbo-frame[target=_top] .film-times__empty a[href='/cinemas']", { text: "Follow a cinema" }, path
      assert_select ".showtime, .film-times__day", { count: 0 }, path
      assert_no_match "No more showings", response.body
    end
  end

  test "without an account, visitors are told to follow a cinema, and nothing is kept about them" do
    assert_no_difference(-> { User.count }) { assert_told_to_follow }
    assert_nil cookies[:guest]
  end

  test "a guest following nothing is told to follow a cinema" do
    follow_as_guest
    delete cinema_follow_path(@odeon)
    assert_told_to_follow
  end

  test "a guest sees the films at the cinemas they follow, and no others" do
    follow_as_guest
    assert_films_shown

    follow_as_guest cinemas(:vue_hull)
    delete cinema_follow_path(@odeon)
    get "/"
    assert_select ".wall-page__cinema", "Vue Hull"
    assert_select ".film-card", count: 0
  end

  test "an account following nothing is told to follow a cinema" do
    sign_in users(:jo)
    assert_told_to_follow
  end

  test "an account sees the films at the cinemas it follows" do
    sign_in users(:sam)
    assert_films_shown
  end

  test "a film that doesn't exist says the same to someone following nothing" do
    [ "/films/0", "/films/0/days" ].each do |path|
      get path
      assert_response :success, path
      assert_select "turbo-frame .film-times__empty", { text: "Follow a cinema to see its times." }, path
    end
  end

  test "visitors and guests aren't told about unmatched titles" do
    FilmAlias.create!(raw_title: "Mystery One")
    get "/"
    assert_select "[data-unmatched-count]", count: 0
    follow_as_guest
    get "/"
    assert_response :success
    assert_select "[data-unmatched-count]", count: 0
  end

  # One arriving after signing up or in would bring back the guest's cookie, or after
  # signing out the account's session.
  test "a reply for a frame sets no cookies and saves no visit, but the page holding it does" do
    follow_as_guest
    guest = viewer
    get "/"
    travel 31.minutes
    Cinema.update_all(refresh_attempted_at: nil)

    assert_no_enqueued_jobs do
      assert_no_changes(-> { guest.reload.last_visited_at }) do
        [ "times", "day" ].product(@own_pages).each do |frame, path|
          get path, headers: { "Turbo-Frame" => "film_#{@film.id}_#{frame}" }
          assert_response :success
          assert_nil response.headers["Set-Cookie"], "#{path} #{frame}"
        end
      end
    end

    assert_enqueued_with(job: Showings::RefreshCinemaJob) { get "/" }
    assert_equal Time.current, guest.reload.last_visited_at
    assert_match(/^guest=/, Array(response.headers["Set-Cookie"]).join("\n"))
  end
end
