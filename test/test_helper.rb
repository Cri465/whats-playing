ENV["RAILS_ENV"] ||= "test"
require_relative "../config/environment"
require "rails/test_help"
require_relative "support/empty_database"
require_relative "support/network_guard"
require_relative "support/fake_tmdb"
require_relative "support/fixture_scraper"

module ActiveSupport
  class TestCase
    # Run tests in parallel with specified workers
    parallelize(workers: :number_of_processors)

    # Loading fixtures in any order, and Rails' own check of their foreign keys,
    # need a PostgreSQL superuser, which a developer's user may not be. So load
    # parents first; FixturesTest checks that every parent exists.
    ActiveRecord.verify_foreign_keys_for_fixtures = false
    fixtures :all
    self.fixture_table_names = %w[chains films users] | fixture_table_names

    include TmdbHelpers

    # Never read the developer's real TMDB token from credentials.
    setup { Tmdb.token = nil }
    # Every test's requests come from one address, and the counts outlast a test.
    setup { FollowsController::NEW_GUEST_COUNTS.clear }
    teardown { Tmdb.remove_instance_variable(:@token) if Tmdb.instance_variable_defined?(:@token) }
  end
end

class ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers

  # Who the last request was from: an account, a guest or nobody.
  def viewer = controller.send(:viewer)

  # Everything Rails logs while the block runs.
  def logged
    output = StringIO.new
    logger = ActiveSupport::Logger.new(output, level: :info)
    Rails.logger.broadcast_to(logger)
    yield
    output.string
  ensure
    Rails.logger.stop_broadcasting_to(logger)
  end
end
