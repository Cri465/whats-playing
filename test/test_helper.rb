ENV["RAILS_ENV"] ||= "test"
require_relative "../config/environment"
require "rails/test_help"
require_relative "support/factories"

module ActiveSupport
  class TestCase
    parallelize(workers: :number_of_processors)
    include Factories
    include ActiveRecord::Assertions::QueryAssertions
  end
end

module ActionDispatch
  class IntegrationTest
    include Devise::Test::IntegrationHelpers
  end
end
