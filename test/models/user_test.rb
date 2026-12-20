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
end
