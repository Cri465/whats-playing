require "test_helper"

class UserTest < ActiveSupport::TestCase
  test "email and password are required" do
    user = User.new
    assert_not user.valid?
    assert user.errors.added?(:email, :blank)
    assert user.errors.added?(:password, :blank)
  end

  test "a duplicate email is invalid" do
    create_user(email: "a@example.com")
    assert_not User.new(email: "A@example.com", password: "password123").valid?
  end

  test "the builder makes a valid user" do
    assert create_user.persisted?
  end

  test "admin defaults to false" do
    assert_equal false, create_user.reload.admin
  end

  test "search radius defaults to 10" do
    assert_equal 10, User.new.search_radius_miles
  end

  test "search radius must be between 1 and 500" do
    user = create_user
    [ 0, 501 ].each do |radius|
      user.search_radius_miles = radius
      assert_not user.valid?, "#{radius} should be invalid"
    end
    [ 1, 500 ].each do |radius|
      user.search_radius_miles = radius
      assert user.valid?, "#{radius} should be valid"
    end
  end

  test "coordinates are range checked" do
    user = create_user
    user.home_latitude = 91
    assert_not user.valid?
    user.home_latitude = 51.5
    user.home_longitude = 181
    assert_not user.valid?
    user.home_longitude = -0.12
    assert user.valid?
  end

  test "new accounts are not located" do
    assert_not create_user.located?
  end

  test "located needs both coordinates" do
    assert_not User.new(home_latitude: 51.5).located?
    assert_not User.new(home_longitude: -0.12).located?
    assert User.new(home_latitude: 51.5, home_longitude: -0.12).located?
  end
end
