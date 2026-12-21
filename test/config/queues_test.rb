require "test_helper"

class QueuesTest < ActiveSupport::TestCase
  %w[production development].each do |env|
    test "configures a dedicated within_5_seconds worker in #{env}" do
      config = YAML.load(ERB.new(File.read(Rails.root.join("config/queue.yml"))).result, aliases: true)
      workers = config.fetch(env).fetch("workers")

      fast = workers.select { _1["queues"] == [ "within_5_seconds" ] }
      assert_equal 1, fast.size
      assert_equal 1, fast.first["polling_interval"]

      slow = workers.select { _1["queues"] == %w[within_5_minutes within_1_hour within_1_day] }
      assert_equal 1, slow.size
      assert_equal 10, slow.first["polling_interval"]

      assert workers.none? { Array(_1["queues"]).include?("*") }
    end
  end
end
