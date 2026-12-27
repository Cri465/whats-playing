require "test_helper"

# Two requests about one guest at once, on their own database connections, so nothing
# here can run inside the usual test transaction. The fixtures are loaded afresh
# after each test.
class ConcurrentGuestsTest < ActiveSupport::TestCase
  self.use_transactional_tests = false

  test "two follows at once can't pass the limit" do
    guest = users(:kim)
    (User::GUEST_LIMIT - 1).times do |i|
      cinema = chains(:vue).cinemas.create!(name: "Vue #{i}", site_slug: "c#{i}")
      UserCinema.insert!({ user_id: guest.id, cinema_id: cinema.id })
    end
    first, second = at_once(-> { guest.follow(cinemas(:odeon_hull)) },
                            -> { User.find(guest.id).follow(cinemas(:vue_hull)) })
    assert_kind_of UserCinema, first
    assert_nil second
    assert_equal User::GUEST_LIMIT, guest.user_cinemas.count
  end

  test "two moves of one guest at once move the follows once" do
    follow = UserCinema.create!(user: users(:kim), cinema: cinemas(:odeon_hull))
    jo, kim = users(:jo, :kim)
    at_once(-> { jo.take_follows_from(kim) }, -> { User.find(jo.id).take_follows_from(kim) })
    assert_equal [ follow ], jo.user_cinemas.to_a
    assert_not User.exists?(kim.id)
  end

  test "an account following a cinema while a guest's follow of it is moved follows it once" do
    follow = UserCinema.create!(user: users(:kim), cinema: cinemas(:odeon_hull))
    jo, kim = users(:jo, :kim)
    _, second = at_once(-> { jo.take_follows_from(kim) }, -> { User.find(jo.id).follow(cinemas(:odeon_hull)) })
    assert_equal follow, second
    assert_equal [ follow ], jo.user_cinemas.to_a
  end

  test "a guest's follow is moved when the account is following the cinema at that moment" do
    UserCinema.create!(user: users(:kim), cinema: cinemas(:odeon_hull))
    jo, kim = users(:jo, :kim)
    first, = at_once(-> { jo.follow(cinemas(:odeon_hull)) }, -> { User.find(jo.id).take_follows_from(kim) })
    assert_equal [ first ], jo.user_cinemas.to_a
    assert_not User.exists?(kim.id)
  end

  test "an account's follow waiting for a move to finish doesn't hold it up" do
    follow = UserCinema.create!(user: users(:kim), cinema: cinemas(:odeon_hull))
    jo, kim = users(:jo, :kim)
    _, second = at_once(-> { jo.lock! }, -> { User.find(jo.id).follow(cinemas(:odeon_hull)) }, -> { jo.take_follows_from(kim) })
    assert_equal follow, second
    assert_equal [ follow ], jo.user_cinemas.to_a
  end

  test "a follow the guest is making as the move starts is moved too" do
    jo, kim = users(:jo, :kim)
    follow, = at_once(-> { User.find(kim.id).follow(cinemas(:odeon_hull)) }, -> { jo.take_follows_from(kim) })
    assert_equal [ follow ], jo.user_cinemas.to_a
    assert_not User.exists?(kim.id)
  end

  private

  # Runs the first, and starts the second before the first is committed. The first
  # does the rest and commits only when the second is waiting on it or done.
  def at_once(first, second, rest = -> { })
    cinemas(:odeon_hull, :vue_hull) # loaded here, not in the thread
    thread = pid = nil
    result = User.transaction do
      first.call.tap do
        thread = Thread.new do
          User.connection_pool.with_connection do |connection|
            pid = connection.select_value("SELECT pg_backend_pid()")
            second.call
          end
        end
        wait_until { !thread.alive? || (pid && waiting_on_a_lock?(pid)) }
        rest.call
      end
    end
    [ result, thread.value ]
  end

  def waiting_on_a_lock?(pid)
    User.uncached do
      User.connection.select_value("SELECT EXISTS (SELECT 1 FROM pg_locks WHERE NOT granted AND pid = #{Integer(pid)})")
    end
  end

  def wait_until(limit: 5)
    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + limit
    until yield
      flunk "the second request neither finished nor waited" if Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline
      sleep 0.01
    end
  end
end
