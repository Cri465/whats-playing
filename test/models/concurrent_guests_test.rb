require "test_helper"

# Two requests for one guest at once, on their own database connections, so nothing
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

  private

  # Runs the first, and starts the second before the first is committed. The first
  # commits only when the second is waiting on it or done.
  def at_once(first, second)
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
