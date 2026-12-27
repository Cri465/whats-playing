require "test_helper"

class VisitRefreshTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup do
    @user = users(:jo)
    @cinemas = Array.new(12) do |i|
      cinema = chains(:vue).cinemas.create!(name: "Vue #{i}", site_slug: "c#{i}")
      UserCinema.create!(user: @user, cinema: cinema, created_at: (12 - i).hours.ago)
      cinema
    end
    # Undo what following did, so each test starts with stale cinemas and no jobs.
    Cinema.where(id: @cinemas).update_all(refresh_attempted_at: nil)
    clear_enqueued_jobs
  end

  def refresh_jobs
    enqueued_jobs.select { |job| job["job_class"] == "Showings::RefreshCinemaJob" }
  end

  def cinema_id(job) = job["arguments"].first["_aj_globalid"][/\d+\z/].to_i

  test "first page load of a visit queues stale cinemas" do
    sign_in @user
    get "/"
    urgent = refresh_jobs.select { |job| job["queue_name"] == "within_5_seconds" }
    background = refresh_jobs.select { |job| job["queue_name"] == "within_5_minutes" }
    assert_equal 10, urgent.size
    assert_equal 2, background.size
    # c11 was followed most recently, c0 least.
    assert_equal @cinemas.last(10).reverse.map(&:id), urgent.map { |job| cinema_id(job) }
    assert_equal @cinemas.first(2).reverse.map(&:id), background.map { |job| cinema_id(job) }
  end

  test "later loads in the visit queue nothing" do
    sign_in @user
    get "/"
    clear_enqueued_jobs
    Cinema.update_all(refresh_attempted_at: nil)
    get "/"
    assert_empty refresh_jobs
  end

  test "a new visit after 30 minutes checks again" do
    sign_in @user
    get "/"
    clear_enqueued_jobs
    travel 31.minutes do
      Cinema.update_all(refresh_attempted_at: nil)
      get "/"
      assert_equal 12, refresh_jobs.size
    end
  end

  test "signed-out requests queue nothing" do
    get "/"
    assert_empty refresh_jobs
  end

  # Someone without an account, back after longer than a visit, with a stale cinema.
  def return_as_guest(after:)
    post cinema_follow_path(cinemas(:vue_leeds))
    get "/cinemas"
    clear_enqueued_jobs
    Cinema.update_all(refresh_attempted_at: nil)
    travel after
    User.guests.order(:created_at).last
  end

  def guest_cookie_set = Array(response.headers["Set-Cookie"]).flat_map(&:lines).find { |line| line.start_with?("guest=") }

  test "a guest's visit queues their stale cinemas, and keeps them and their cookie for another 90 days" do
    freeze_time
    guest = return_as_guest(after: 80.days)
    get "/cinemas"
    assert_equal [ cinemas(:vue_leeds).id ], refresh_jobs.map { |job| cinema_id(job) }
    assert_equal Time.current, guest.reload.last_visited_at
    assert_includes guest_cookie_set, "expires=#{90.days.from_now.httpdate}"

    travel 80.days # longer than the first cookie lasted
    get "/cinemas"
    assert_select "[data-followed]", count: 1
  end

  test "later loads in a guest's visit queue nothing and write nothing" do
    freeze_time
    guest = return_as_guest(after: 29.minutes)
    assert_no_changes(-> { guest.reload.last_visited_at }) { get "/cinemas" }
    assert_empty refresh_jobs
    assert_nil guest_cookie_set
  end

  test "a guest's visit is remembered even when queueing fails" do
    freeze_time
    guest = return_as_guest(after: 80.days)
    queueing_fails { get "/cinemas" }
    assert_response :success
    assert_equal Time.current, guest.reload.last_visited_at
  end

  test "an account's visit sets no guest cookie" do
    sign_in @user
    get "/cinemas"
    assert_nil guest_cookie_set
    assert_nil @user.reload.last_visited_at
  end

  test "a failure is logged and the page still renders, trying again next load" do
    sign_in @user
    queueing_fails { get "/" }
    assert_response :success
    assert_nil session[:refreshed_at]
  end

  def queueing_fails
    original = Showings::QueueRefresh.method(:call)
    Showings::QueueRefresh.define_singleton_method(:call) { |*, **| raise "boom" }
    yield
  ensure
    Showings::QueueRefresh.define_singleton_method(:call, original)
  end
end
