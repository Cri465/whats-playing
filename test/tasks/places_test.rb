require "test_helper"
require "rake"

class PlacesTasksTest < ActiveSupport::TestCase
  setup { Rails.application.load_tasks unless Rake::Task.task_defined?("places:import") }

  test "places:import aborts with the reason when the download fails, changing nothing" do
    before = Place.order(:id).to_a
    stub_request(:get, /download\.geonames\.org/).to_return(status: 503)
    error = nil
    _, err = capture_io { error = assert_raises(SystemExit) { Rake::Task["places:import"].tap(&:reenable).invoke } }
    assert_equal 1, error.status
    assert_match(/Places were not imported: .*503/, err)
    assert_not_empty before
    assert_equal before, Place.order(:id).to_a
  end
end
