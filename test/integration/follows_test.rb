require "test_helper"

class FollowsTest < ActionDispatch::IntegrationTest
  include EmptyDatabase
  include ActiveJob::TestHelper

  RESULTS = "http://www.example.com/cinemas?lat=53.8&lng=-1.55&place=Leeds&radius=10"

  setup do
    @user = create_user
    @cinema = create_cinema(name: "Vue Leeds", site_slug: "leeds", latitude: 53.80, longitude: -1.55)
    sign_in @user
  end

  test "following from the results queues a refresh and returns to them" do
    get RESULTS
    assert_select "[data-cinema] form[action='/cinemas/#{@cinema.id}/follow'] button", text: "Follow"

    assert_enqueued_with(job: Showings::RefreshCinemaJob, queue: "within_5_seconds") do
      post cinema_follow_path(@cinema), headers: { "Referer" => RESULTS }
    end
    assert_redirected_to RESULTS
    assert_equal [ @cinema ], @user.followed_cinemas.to_a

    follow_redirect!
    assert_select "[data-cinema] form[action='/cinemas/#{@cinema.id}/follow'] button", text: "Unfollow"
  end

  test "unfollowing takes the cinema off the listings page" do
    @user.follow(@cinema)
    create_showing(cinema: @cinema, release: create_release(film: create_film(title: "Vertigo")))
    get "/showings"
    assert_select "li", text: /Vertigo/

    delete cinema_follow_path(@cinema), headers: { "Referer" => RESULTS }
    assert_redirected_to RESULTS
    get "/showings"
    assert_select "li", text: /Vertigo/, count: 0
  end

  test "following twice, and unfollowing what isn't followed, do no harm" do
    2.times { post cinema_follow_path(@cinema) }
    assert_redirected_to cinemas_path
    assert_equal 1, @user.user_cinemas.count
    2.times { delete cinema_follow_path(@cinema) }
    assert_redirected_to cinemas_path
    assert_equal 0, @user.user_cinemas.count
  end

  test "a cinema we can't fetch, or that doesn't exist, can't be followed" do
    get "/cinemas" # starts the session, which a 404 would not
    closed = create_cinema(site_slug: "closed", active: false)
    [ closed.id, 0 ].each do |id|
      post "/cinemas/#{id}/follow"
      assert_response :not_found
    end
    assert_equal 0, @user.user_cinemas.count
  end

  test "a cinema that has since closed can still be unfollowed" do
    @user.follow(@cinema)
    @cinema.update!(active: false)
    delete cinema_follow_path(@cinema)
    assert_equal 0, @user.user_cinemas.count
  end

  test "it needs signing in, and never returns to another site" do
    post cinema_follow_path(@cinema), headers: { "Referer" => "https://evil.example.com/" }
    assert_redirected_to cinemas_path
    sign_out @user
    delete cinema_follow_path(@cinema)
    assert_redirected_to new_user_session_path
    assert_equal 1, @user.user_cinemas.count
  end
end
