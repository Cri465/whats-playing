require "test_helper"

# How many new guests one connection can make in an hour.
class NewGuestLimitTest < ActionDispatch::IntegrationTest
  RESULTS = "http://www.example.com/cinemas?lat=53.8&lng=-1.55&place=Leeds&radius=10"
  REFUSED = "Too many people are starting to follow cinemas from your connection. Try again in an hour."

  # The test environment's cache keeps nothing, so these tests count in a real one.
  setup do
    store = ActiveSupport::Cache::MemoryStore.new
    counted = @counted = []
    FollowsController.cache_store.define_singleton_method(:increment) do |key, *args, **options|
      counted << key
      store.increment(key, *args, **options)
    end
  end

  teardown { FollowsController.cache_store.singleton_class.remove_method(:increment) }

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
    assert_difference(-> { @counted.size }, 1) { follow }
    assert_queries_match(/"users"."guest" =/, count: 1) { follow cinemas(:odeon_hull) }
    assert_equal 1, @counted.size
  end

  test "accounts aren't counted, and cost no guest lookup" do
    sign_in users(:jo)
    assert_no_queries_match(/"users"."guest" =/) { follow }
    assert_equal [ cinemas(:vue_leeds) ], users(:jo).followed_cinemas.to_a
    assert_empty @counted
  end

  test "unfollowing isn't counted" do
    delete cinema_follow_path(cinemas(:vue_leeds))
    assert_empty @counted
  end
end
