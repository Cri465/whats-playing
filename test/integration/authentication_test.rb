require "test_helper"

class AuthenticationTest < ActionDispatch::IntegrationTest
  include EmptyDatabase
  test "the sign in and sign up pages load" do
    get "/users/sign_in"
    assert_response :success
    get "/users/sign_up"
    assert_response :success
  end

  test "a wrong password shows an alert" do
    user = create_user
    post "/users/sign_in", params: { user: { email: user.email, password: "wrong-password" } }
    assert_response :unprocessable_content
    assert_select "[data-flash=alert]"
  end
end
