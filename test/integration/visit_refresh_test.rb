require "test_helper"

class VisitRefreshTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup do
    @user = create_user
    @chain = create_chain
    @cinemas = Array.new(12) do |i|
      cinema = create_cinema(chain: @chain, site_slug: "c#{i}")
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
    get "/showings"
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
    get "/showings"
    clear_enqueued_jobs
    Cinema.update_all(refresh_attempted_at: nil)
    get "/showings"
    assert_empty refresh_jobs
  end

  test "a new visit after 30 minutes checks again" do
    sign_in @user
    get "/showings"
    clear_enqueued_jobs
    travel 31.minutes do
      Cinema.update_all(refresh_attempted_at: nil)
      get "/showings"
      assert_equal 12, refresh_jobs.size
    end
  end

  test "signed-out requests queue nothing" do
    get "/showings"
    assert_empty refresh_jobs
  end

  test "muted follows are not refreshed" do
    UserCinema.where(user: @user).update_all(muted: true)
    sign_in @user
    get "/showings"
    assert_empty refresh_jobs
  end

  test "a failure is logged and the page still renders, trying again next load" do
    sign_in @user
    original = Showings::QueueRefresh.method(:call)
    Showings::QueueRefresh.define_singleton_method(:call) { |*, **| raise "boom" }
    begin
      get "/showings"
      assert_response :success
      assert_nil session[:refreshed_at]
    ensure
      Showings::QueueRefresh.define_singleton_method(:call, original)
    end
  end
end
