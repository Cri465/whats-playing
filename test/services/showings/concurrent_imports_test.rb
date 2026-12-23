require "test_helper"

# Two imports overlapping on their own database connections, so nothing here can
# run inside the usual test transaction: teardown deletes what was made.
class Showings::ConcurrentImportsTest < ActiveSupport::TestCase
  include EmptyDatabase
  self.use_transactional_tests = false

  FakeScraper = Struct.new(:rows) do
    def fetch_showings(_cinemas, from:, to:) = rows
  end

  # Saves its rows, then keeps its transaction open while the block runs.
  class PausingImporter < Showings::Importer
    attr_accessor :pause

    private

    def withdraw_unseen(...)
      pause.call
      super
    end
  end

  teardown do
    [ Chain, Film, User ].each(&:destroy_all)
  end

  test "a title new to the chain, at two of its cinemas" do
    create_film(title: "Vertigo", year: 1958)
    chain = create_chain
    assert_both_saved import_together(followed_cinema(chain), followed_cinema(chain))
    assert_equal 1, FilmAlias.count
  end

  test "a brand-new film, at two chains" do
    assert_both_saved import_together(followed_cinema(create_chain), followed_cinema(create_chain))
    assert_equal 1, Film.count
    assert_equal 0, FilmAlias.unmatched.count
  end

  test "a known title with no release yet" do
    film = create_film(title: "Vertigo", year: 1958)
    chain = create_chain
    FilmAlias.create!(source_chain: chain, raw_title: "Vertigo", film: film, confidence: 1.0)
    assert_both_saved import_together(followed_cinema(chain), followed_cinema(chain))
  end

  private

  def assert_both_saved(runs)
    assert_equal [ [ "succeeded", 1, nil ] ] * 2, runs.map { |run| [ run.status, run.showings_created, run.error_message ] }
    assert_equal 2, Showing.count
    assert_equal 1, Release.count
  end

  def followed_cinema(chain)
    create_cinema(chain: chain, site_slug: "site-#{chain.cinemas.count}").tap { |cinema| create_user.follow(cinema) }
  end

  # Starts the second import once the first has saved its rows, and lets the first
  # finish only when the second is waiting on it or done.
  def import_together(first, second)
    second_import = second_pid = nil
    importer = PausingImporter.new(first.chain, scraper_for(first), [ first ])
    importer.pause = lambda do
      second_import = Thread.new do
        ActiveRecord::Base.connection_pool.with_connection do |connection|
          second_pid = connection.select_value("SELECT pg_backend_pid()")
          Showings::Importer.call(chain: second.chain, scraper: scraper_for(second), cinemas: [ second ])
        end
      end
      wait_until { !second_import.alive? || (second_pid && waiting_on_a_lock?(second_pid)) }
    end
    [ importer.call, second_import.value ]
  end

  def scraper_for(cinema)
    FakeScraper.new([ Scrapers::ShowingData.new(
      cinema_site_slug: cinema.site_slug, raw_title: "Vertigo", starts_at: 2.days.from_now.change(usec: 0),
      film: Scrapers::FilmData.new(title: "Vertigo", year: 1958)
    ) ])
  end

  # pg_locks is always current; pg_stat_activity is cached for the whole transaction.
  def waiting_on_a_lock?(pid)
    ActiveRecord::Base.uncached do
      ActiveRecord::Base.connection.select_value("SELECT EXISTS (SELECT 1 FROM pg_locks WHERE NOT granted AND pid = #{Integer(pid)})")
    end
  end

  def wait_until(limit: 5)
    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + limit
    until yield
      flunk "the second import neither finished nor waited" if Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline
      sleep 0.01
    end
  end
end
