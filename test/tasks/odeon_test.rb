require "test_helper"
require "rake"

class OdeonTasksTest < ActiveSupport::TestCase
  setup do
    Rails.application.load_tasks unless Rake::Task.task_defined?("odeon:sync_cinemas")
  end

  # The task calls Cinemas::Sync.call with the real gem and its
  # token, which the network guard blocks, so the test swaps the call itself.
  test "odeon:sync_cinemas prints one line of counts" do
    original = Cinemas::Sync.method(:call)
    Cinemas::Sync.define_singleton_method(:call) do |*, **|
      Cinemas::Sync::Result.new(created: 3, updated: 2, deactivated: 1)
    end
    task = Rake::Task["odeon:sync_cinemas"]
    task.reenable
    output = capture_io { task.invoke }.first
    assert_equal "ODEON cinemas: 3 created, 2 updated, 1 deactivated\n", output
  ensure
    Cinemas::Sync.define_singleton_method(:call, original)
  end
end
