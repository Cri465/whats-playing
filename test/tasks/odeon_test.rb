require "test_helper"
require "rake"

class OdeonTasksTest < ActiveSupport::TestCase
  setup do
    Rails.application.load_tasks unless Rake::Task.task_defined?("odeon:sync_cinemas")
  end

  # The task calls Odeon::CinemaSync.call with its defaults (the real gem and
  # token), which the network guard blocks, so the test swaps the call itself.
  test "odeon:sync_cinemas prints one line of counts" do
    original = Odeon::CinemaSync.method(:call)
    Odeon::CinemaSync.define_singleton_method(:call) do |**|
      Odeon::CinemaSync::Result.new(created: 3, updated: 2, deactivated: 1)
    end
    task = Rake::Task["odeon:sync_cinemas"]
    task.reenable
    output = capture_io { task.invoke }.first
    assert_equal "ODEON cinemas: 3 created, 2 updated, 1 deactivated\n", output
  ensure
    Odeon::CinemaSync.define_singleton_method(:call, original)
  end
end
