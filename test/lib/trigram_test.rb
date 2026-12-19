require "test_helper"

class TrigramTest < ActiveSupport::TestCase
  test "pg_trgm similarity is available" do
    similarity = ActiveRecord::Base.connection.select_value("SELECT similarity('vertigo', 'vertigo')")

    assert_equal 1.0, similarity
  end
end
