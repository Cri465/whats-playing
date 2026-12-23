ENV["RAILS_ENV"] ||= "test"
require_relative "../config/environment"
require "rails/test_help"
require_relative "support/builders"
require_relative "support/network_guard"
require_relative "support/fake_tmdb"
require_relative "support/fixture_scraper"

module ActiveSupport
  class TestCase
    # Run tests in parallel with specified workers
    parallelize(workers: :number_of_processors)

    include Builders
    include TmdbHelpers

    # Never read the developer's real TMDB token from credentials.
    setup { Tmdb.token = nil }
    teardown { Tmdb.remove_instance_variable(:@token) if Tmdb.instance_variable_defined?(:@token) }
  end
end

class ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers
end
