require "test_helper"

class UserTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper
  include ActionMailer::TestHelper

  test "email and password are required" do
    user = User.new
    assert_not user.valid?
    assert user.errors.added?(:email, :blank)
    assert user.errors.added?(:password, :blank)
  end

  test "a duplicate email is invalid" do
    assert_not User.new(email: "JO@example.com", password: "password123").valid?
  end

  test "admin defaults to false" do
    assert_equal false, User.create!(email: "new@example.com", password: "password123").reload.admin
  end

  test "a new account is not a guest" do
    assert_equal false, User.create!(email: "new@example.com", password: "password123").reload.guest
  end

  test "create_guest! makes a guest without an email or password, just visited" do
    freeze_time do
      guest = User.create_guest!.reload
      assert guest.guest?
      assert_nil guest.email
      assert_empty guest.encrypted_password
      assert_equal Time.current, guest.last_visited_at
    end
  end

  test "there can be many guests" do
    assert_difference -> { User.guests.count }, 2 do
      2.times { User.create_guest! }
    end
  end

  test "guests leaves out accounts" do
    assert_equal [ users(:kim) ], User.guests.to_a
  end

  test "the database refuses an account without an email" do
    error = assert_raises(ActiveRecord::StatementInvalid) { User.new.save!(validate: false) }
    assert_kind_of PG::CheckViolation, error.cause
  end

  test "no email or password signs in to a guest" do
    [ nil, "", " " ].each do |blank|
      found = User.find_for_database_authentication(email: blank)
      [ nil, "", " ", "password123" ].each { |password| assert_not found&.valid_password?(password) }
      assert_not users(:kim).valid_password?(blank)
    end
  end

  test "a password reset can't find a guest" do
    [ {}, { email: nil }, { email: "" }, { email: " " } ].each do |attributes|
      assert_no_emails { assert_not User.send_reset_password_instructions(attributes).persisted? }
    end
    [ nil, "" ].each do |token|
      reset = User.reset_password_by_token(reset_password_token: token, password: "password123", password_confirmation: "password123")
      assert_not reset.persisted?
    end
    assert_nil users(:kim).reload.reset_password_token
    assert_empty users(:kim).encrypted_password
  end

  test "followed_cinemas is newest follow first" do
    user = users(:jo)
    old = cinemas(:odeon_hull)
    new = cinemas(:vue_hull)
    user.user_cinemas.create!(cinema: old, created_at: 2.days.ago)
    user.user_cinemas.create!(cinema: new, created_at: 1.day.ago)
    assert_equal [ new, old ], user.followed_cinemas.to_a
  end

  test "follow creates a follow once" do
    user = users(:jo)
    cinema = cinemas(:odeon_hull)
    first = user.follow(cinema)
    assert_kind_of UserCinema, first
    assert_equal first, user.follow(cinema)
    assert_equal [ cinema ], user.cinemas.to_a
  end

  test "follow queues the cinema's refresh" do
    user = users(:jo)
    cinema = cinemas(:odeon_hull)
    assert_enqueued_jobs 1, only: Showings::RefreshCinemaJob do
      user.follow(cinema)
    end
  end

  test "unfollow removes the follow, and is harmless when not following" do
    user = users(:jo)
    cinema = cinemas(:odeon_hull)
    user.follow(cinema)
    user.unfollow(cinema)
    assert_equal 0, user.user_cinemas.count
    assert_nothing_raised { user.unfollow(cinema) }
  end

  # Follows without queueing refreshes. Returns the cinemas, oldest follow first.
  def follow_new_cinemas(user, count)
    Array.new(count) do |i|
      cinema = chains(:vue).cinemas.create!(name: "Vue #{i}", site_slug: "c#{i}")
      UserCinema.insert!({ user_id: user.id, cinema_id: cinema.id, created_at: (count - i).hours.ago })
      cinema
    end
  end

  test "a guest can follow 30 cinemas and no more" do
    guest = users(:kim)
    follow_new_cinemas(guest, 29)
    assert_kind_of UserCinema, guest.follow(cinemas(:odeon_hull))
    assert_no_enqueued_jobs { assert_nil guest.follow(cinemas(:vue_hull)) }
    assert_equal 30, guest.user_cinemas.count
    assert_not_includes guest.cinemas, cinemas(:vue_hull)
  end

  test "a guest following 30 cinemas can follow one of them again" do
    guest = users(:kim)
    followed = follow_new_cinemas(guest, 30)
    assert_equal guest.user_cinemas.find_by!(cinema: followed.first), guest.follow(followed.first)
    assert_equal 30, guest.user_cinemas.count
  end

  test "a guest can follow another cinema after unfollowing one" do
    guest = users(:kim)
    followed = follow_new_cinemas(guest, 30)
    guest.unfollow(followed.first)
    assert_kind_of UserCinema, guest.follow(cinemas(:vue_hull))
  end

  test "an account can follow more than 30 cinemas" do
    user = users(:jo)
    follow_new_cinemas(user, 30)
    assert_kind_of UserCinema, user.follow(cinemas(:vue_hull))
    assert_equal 31, user.user_cinemas.count
  end

  test "a guest's limit counts follows made since the guest was loaded" do
    guest = users(:kim)
    assert_empty guest.user_cinemas.to_a
    follow_new_cinemas(User.find(guest.id), 30)
    assert_nil guest.follow(cinemas(:vue_hull))
  end

  test "a guest's follow queues the cinema's refresh" do
    assert_enqueued_jobs 1, only: Showings::RefreshCinemaJob do
      users(:kim).follow(cinemas(:odeon_hull))
    end
  end

  test "take_follows_from moves a guest's follows, as old as they were, and deletes the guest" do
    user, guest = users(:jo, :kim)
    older, newer = follow_new_cinemas(guest, 2)
    follows = guest.user_cinemas.order(:id).pluck(:id, :cinema_id, :created_at)

    assert_no_enqueued_jobs { user.take_follows_from(guest) }

    assert_equal follows, user.user_cinemas.order(:id).pluck(:id, :cinema_id, :created_at)
    assert_equal [ newer, older ], user.followed_cinemas.to_a
    assert_not User.exists?(guest.id)
  end

  test "take_follows_from keeps the account's own follow of a cinema both follow" do
    user, guest = users(:sam, :kim)
    own = user_cinemas(:sam_odeon_hull)
    UserCinema.insert!({ user_id: guest.id, cinema_id: own.cinema_id, created_at: 1.year.ago })
    moved = follow_new_cinemas(guest, 1)

    user.take_follows_from(guest)

    assert_equal [ own.cinema, *moved ].sort_by(&:id), user.cinemas.sort_by(&:id)
    assert_equal own.created_at, user.user_cinemas.find_by!(cinema: own.cinema).created_at
    assert_not User.exists?(guest.id)
  end

  test "take_follows_from can take an account past a guest's limit" do
    user, guest = users(:sam, :kim)
    follow_new_cinemas(guest, 30)
    user.take_follows_from(guest)
    assert_equal 31, user.user_cinemas.count
  end

  test "take_follows_from takes follows made since the guest was loaded" do
    user, guest = users(:jo, :kim)
    assert_empty guest.user_cinemas.to_a
    followed = follow_new_cinemas(User.find(guest.id), 1)
    user.take_follows_from(guest)
    assert_equal followed, user.cinemas.to_a
  end

  test "take_follows_from does nothing when the guest has gone" do
    user, guest = users(:sam, :kim)
    User.find(guest.id).destroy!
    assert_no_difference -> { UserCinema.count } do
      assert_nothing_raised { user.take_follows_from(guest) }
    end
  end

  test "take_follows_from takes nothing from an account" do
    [ users(:jo), users(:sam) ].each do |user|
      user.take_follows_from(users(:sam))
      assert User.exists?(users(:sam).id)
      assert_equal [ user_cinemas(:sam_odeon_hull) ], users(:sam).user_cinemas.reload.to_a
    end
  end

  def queued_refreshes
    enqueued_jobs.select { |job| job["job_class"] == "Showings::RefreshCinemaJob" }.map do |job|
      [ job["arguments"].first["_aj_globalid"][/\d+\z/].to_i, job["queue_name"] ]
    end
  end

  test "refresh_stale_cinemas queues the newest 10 urgently and the rest within 5 minutes" do
    user = users(:jo)
    cinemas = Array.new(12) do |i|
      cinema = chains(:vue).cinemas.create!(name: "Vue #{i}", site_slug: "c#{i}")
      UserCinema.create!(user:, cinema:, created_at: (12 - i).hours.ago)
      cinema
    end
    Cinema.update_all(refresh_attempted_at: nil)
    clear_enqueued_jobs

    queued = user.refresh_stale_cinemas

    newest_first = cinemas.reverse
    assert_equal newest_first.map(&:id), queued.map(&:id)
    expected = newest_first.each_with_index.map { |c, i| [ c.id, i < 10 ? "within_5_seconds" : "within_5_minutes" ] }
    assert_equal expected, queued_refreshes
  end

  test "refresh_stale_cinemas skips fresh cinemas" do
    user = users(:jo)
    stale, fresh = cinemas(:odeon_hull, :vue_hull)
    [ stale, fresh ].each { |cinema| user.follow(cinema) }
    Cinema.update_all(refresh_attempted_at: nil)
    fresh.update!(refresh_attempted_at: Time.current)
    clear_enqueued_jobs

    assert_equal [ stale.id ], user.refresh_stale_cinemas.map(&:id)
    assert_equal [ [ stale.id, "within_5_seconds" ] ], queued_refreshes
  end
end
