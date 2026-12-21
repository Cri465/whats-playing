require "test_helper"
require "rake"

class CinemasTasksTest < ActiveSupport::TestCase
  setup do
    Rails.application.load_tasks unless Rake::Task.task_defined?("cinemas:sync")
    @original = Cinemas::Sync.method(:call)
    @synced = []
  end

  teardown do
    Cinemas::Sync.define_singleton_method(:call, @original)
  end

  # The task calls Cinemas::Sync.call with the real gems and tokens, which the
  # network guard blocks, so the tests swap the call itself.
  def stub_sync(failing: [])
    synced = @synced
    Cinemas::Sync.define_singleton_method(:call) do |chain_gem, **|
      synced << chain_gem.slug
      raise "#{chain_gem.name} is down" if failing.include?(chain_gem.slug)

      Cinemas::Sync::Result.new(created: 3, updated: 2, deactivated: 1)
    end
  end

  def run_task(*slugs)
    task = Rake::Task["cinemas:sync"]
    task.reenable
    task.invoke(*slugs)
  end

  test "cinemas:sync syncs every chain, one line each, in order" do
    stub_sync
    output = capture_io { run_task }.first
    assert_equal %w[odeon vue cineworld everyman showcase], @synced
    assert_equal [ "ODEON", "Vue", "Cineworld", "Everyman", "Showcase" ].map { |name| "#{name} cinemas: 3 created, 2 updated, 1 deactivated" },
                 output.lines.map(&:chomp)
  end

  test "cinemas:sync syncs one chain by slug" do
    stub_sync
    assert_equal "Vue cinemas: 3 created, 2 updated, 1 deactivated\n", capture_io { run_task("vue") }.first
    assert_equal %w[vue], @synced
  end

  test "cinemas:sync syncs several chains by slug, in chain order" do
    stub_sync
    output = capture_io { run_task("vue", "cineworld") }.first
    assert_equal %w[vue cineworld], @synced
    assert_equal 2, output.lines.size
  end

  test "a failing chain is reported and the rest carry on" do
    stub_sync(failing: %w[vue])
    lines = capture_io { run_task }.first.lines.map(&:chomp)
    assert_equal %w[odeon vue cineworld everyman showcase], @synced
    assert_equal 5, lines.size
    assert_equal "Vue cinemas: failed: Vue is down", lines[1]
    assert_match(/\ACineworld cinemas: 3 created/, lines[2])
  end

  test "an unknown slug aborts before any chain syncs" do
    stub_sync
    error = nil
    _, err = capture_io { error = assert_raises(SystemExit) { run_task("vue", "nope") } }
    assert_equal 1, error.status
    assert_includes err, "Unknown chain nope. Known chains: odeon, vue, cineworld, everyman, showcase"
    assert_empty @synced
  end
end
