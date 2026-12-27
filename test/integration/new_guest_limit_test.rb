require "test_helper"

# How many new guests one connection can make in an hour.
class NewGuestLimitTest < ActionDispatch::IntegrationTest
  RESULTS = "http://www.example.com/cinemas?lat=53.8&lng=-1.55&place=Leeds&radius=10"
  REFUSED = "Too many people are starting to follow cinemas from your connection. Try again in an hour."

  def follow(cinema = cinemas(:vue_leeds), from: "203.0.113.1")
    post cinema_follow_path(cinema), headers: { "Referer" => RESULTS }, env: { "REMOTE_ADDR" => from }
  end

  # Each follows from a browser of their own.
  def new_visitors_follow(count, **)
    count.times do
      reset!
      follow(**)
    end
  end

  # What a cache of any kind was asked to do while the block ran.
  def cache_events(&) = capture_notifications(/\Acache_.*\.active_support\z/, &)

  test "the 31st new guest from a connection in an hour is refused" do
    assert_difference(-> { User.guests.count }, 30) { new_visitors_follow 30 }
    assert_no_difference(-> { User.count }) { new_visitors_follow 1 }
    assert_redirected_to RESULTS
    assert_nil cookies[:guest]
    follow_redirect!
    assert_select "[data-flash=alert]", REFUSED
  end

  test "other connections can still make guests, and so can this one after an hour" do
    freeze_time
    new_visitors_follow 30
    assert_difference(-> { User.guests.count }, 1) { new_visitors_follow 1, from: "203.0.113.2" }
    travel 59.minutes
    assert_no_difference(-> { User.count }) { new_visitors_follow 1 }
    travel 2.minutes
    assert_difference(-> { User.guests.count }, 1) { new_visitors_follow 1 }
  end

  test "a guest can go on following when their connection is at the limit" do
    new_visitors_follow 30
    guest = User.guests.order(:created_at, :id).last
    assert_difference(-> { guest.user_cinemas.count }, 1) { follow cinemas(:odeon_hull) }
  end

  test "guests who already exist aren't counted, and are looked up only once" do
    follow
    events = cache_events do
      assert_queries_match(/"users"."guest" =/, count: 1) { follow cinemas(:odeon_hull) }
    end
    assert_empty events
  end

  test "accounts aren't counted, and cost no guest lookup" do
    sign_in users(:jo)
    events = cache_events do
      assert_no_queries_match(/"users"."guest" =/) { follow }
    end
    assert_equal [ cinemas(:vue_leeds) ], users(:jo).followed_cinemas.to_a
    assert_empty events
  end

  test "unfollowing isn't counted" do
    assert_empty(cache_events { delete cinema_follow_path(cinemas(:vue_leeds)) })
  end

  test "addresses are counted in memory, and the app's own cache gets nothing" do
    # The test environment's cache keeps nothing and reports nothing, so note what it's asked to count.
    app_cache = FollowsController.cache_store
    counted_by_app = []
    app_cache.define_singleton_method(:increment) do |key, *, **|
      counted_by_app << key
      nil
    end
    events = cache_events { follow }

    assert_equal [ "ActiveSupport::Cache::MemoryStore" ], events.map { |event| event.payload[:store] }.uniq
    assert_empty counted_by_app
  ensure
    app_cache.singleton_class.remove_method(:increment)
  end
end
