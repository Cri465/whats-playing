require "test_helper"

# Fixtures are inserted without validations or callbacks, so check them here.
class FixturesTest < ActiveSupport::TestCase
  test "every fixture is valid" do
    records = fixture_table_names.flat_map { |table| table.classify.constantize.all.to_a }
    assert_not_empty records
    records.each { |record| assert record.valid?, "#{record.class} #{record.id}: #{record.errors.full_messages.to_sentence}" }
  end

  # Validating fills these in, so a wrong one shows up as a change.
  test "values the models work out are the ones they would set" do
    [ Film, Place ].flat_map { |model| model.all.to_a }.each do |record|
      record.valid?
      assert_empty record.changes, record.inspect
    end
  end

  test "every account's password is password123" do
    User.where(guest: false).find_each { |user| assert user.valid_password?("password123"), user.email }
  end
end
