require "test_helper"

class UserTest < ActiveSupport::TestCase
  test "requires an email and password" do
    user = User.new

    assert_not user.valid?
    assert_includes user.errors.attribute_names, :email
    assert_includes user.errors.attribute_names, :password
  end

  test "email is unique" do
    create_user(email: "a@example.test")
    duplicate = User.new(email: "a@example.test", password: "password123")

    assert_not duplicate.valid?
    assert_includes duplicate.errors.attribute_names, :email
  end

  test "defaults to a ten mile search radius" do
    assert_equal 10, create_user.search_radius_miles
  end

  test "search_radius_miles must be positive and bounded" do
    assert_not User.new(search_radius_miles: 0).valid?
    assert_not User.new(search_radius_miles: 501).valid?
  end

  test "a new user has no home coordinates" do
    user = create_user

    assert_nil user.home_coordinates
    assert_not user.located?
  end

  test "located? is true once coordinates are set" do
    user = create_user(home_latitude: 51.5, home_longitude: -0.12)

    assert_equal [ 51.5, -0.12 ], user.home_coordinates
    assert user.located?
  end

  test "coordinates must be within valid ranges" do
    user = User.new(home_latitude: 91.0, home_longitude: -181.0)

    assert_not user.valid?
    assert_includes user.errors.attribute_names, :home_latitude
    assert_includes user.errors.attribute_names, :home_longitude
  end
end
