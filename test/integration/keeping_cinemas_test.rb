require "test_helper"

# A guest's cinemas come with them when they sign up or sign in, through the real forms.
class KeepingCinemasTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  def followed = css_select("[data-followed] [data-name]").map(&:text)

  # The guest this browser becomes by following a cinema.
  def follow_as_guest(cinema = cinemas(:vue_leeds))
    post cinema_follow_path(cinema)
    viewer
  end

  def sign_up(email: "new@example.com", password: "password123")
    post user_registration_path, params: { user: { email:, password:, password_confirmation: password } }
  end

  def sign_in_as(user, password: "password123")
    post user_session_path, params: { user: { email: user.email, password: } }
  end

  def assert_moved(guest, to:, cinemas:)
    assert_equal to, viewer
    assert_equal cinemas, followed
    assert_not User.exists?(guest.id)
    assert cookies[:guest].blank?
  end

  def assert_still_guest(guest)
    get "/cinemas"
    assert_nil controller.current_user
    assert_equal guest, viewer
    assert_equal [ "Vue Leeds" ], followed
  end

  test "signing up keeps the guest's cinemas" do
    guest = follow_as_guest
    sign_up
    get "/cinemas"
    assert_moved guest, to: User.find_by!(email: "new@example.com"), cinemas: [ "Vue Leeds" ]
  end

  test "signing in adds the guest's cinemas to the account's" do
    guest = follow_as_guest
    follow_as_guest cinemas(:odeon_hull) # which Sam follows already
    sign_in_as users(:sam)
    get "/cinemas"
    assert_moved guest, to: users(:sam), cinemas: [ "ODEON Hull", "Vue Leeds" ]
  end

  test "resetting a password keeps the guest's cinemas" do
    guest = follow_as_guest
    token = users(:jo).send_reset_password_instructions
    put user_password_path, params: { user: { reset_password_token: token, password: "new-password", password_confirmation: "new-password" } }
    get "/cinemas"
    assert_moved guest, to: users(:jo), cinemas: [ "Vue Leeds" ]
  end

  test "the account's cinemas are refreshed on the same visit" do
    follow_as_guest
    get "/cinemas"
    assert session[:refreshed_at]
    clear_enqueued_jobs
    Cinema.update_all(refresh_attempted_at: nil)

    sign_in_as users(:sam)
    get "/cinemas"
    queued = enqueued_jobs.select { |job| job["job_class"] == "Showings::RefreshCinemaJob" }
    assert_equal [ cinemas(:odeon_hull), cinemas(:vue_leeds) ].map { |cinema| cinema.to_gid.to_s }.sort,
                 queued.map { |job| job["arguments"].first["_aj_globalid"] }.sort
  end

  test "a wrong password keeps the guest, and signs nobody in" do
    guest = follow_as_guest
    sign_in_as users(:sam), password: "wrong-password"
    assert_response :unprocessable_content
    assert_still_guest guest
  end

  test "a refused sign-up keeps the guest, and signs nobody in" do
    guest = follow_as_guest
    [ { email: users(:sam).email }, { password: "short" } ].each do |refused|
      assert_no_difference(-> { User.count }) { sign_up(**refused) }
      assert_response :unprocessable_content
      assert_still_guest guest
    end
  end

  test "signing out leaves nobody, following nothing" do
    follow_as_guest
    sign_up
    delete destroy_user_session_path # before any page has moved the cinemas
    get "/cinemas"
    assert_nil viewer
    assert_empty followed
    assert cookies[:guest].blank?
    assert_equal [ cinemas(:vue_leeds) ], User.find_by!(email: "new@example.com").followed_cinemas.to_a
  end

  test "a film's times, loading in their frame, leave the move to the next page" do
    guest = follow_as_guest
    sign_up
    get film_path(films(:vertigo)), headers: { "Turbo-Frame" => "film" }
    assert_response :success
    assert User.exists?(guest.id)
    get "/cinemas"
    assert_moved guest, to: User.find_by!(email: "new@example.com"), cinemas: [ "Vue Leeds" ]
  end

  test "a failed move is logged and still signs the person in, and the next page tries again" do
    guest = follow_as_guest
    log = logged do
      moving_fails do
        sign_in_as users(:sam)
        assert_response :see_other
        get "/cinemas"
      end
    end
    assert_response :success
    assert_equal users(:sam), viewer
    assert_equal [ "ODEON Hull" ], followed
    assert_includes log, "Keeping a guest's cinemas failed: RuntimeError: boom"

    get "/cinemas"
    assert_moved guest, to: users(:sam), cinemas: [ "ODEON Hull", "Vue Leeds" ]
  end

  def moving_fails
    original = User.instance_method(:take_follows_from)
    User.define_method(:take_follows_from) { |_| raise "boom" }
    yield
  ensure
    User.define_method(:take_follows_from, original)
  end
end
