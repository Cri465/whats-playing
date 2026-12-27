require "test_helper"

class AuthenticationTest < ActionDispatch::IntegrationTest
  include ActionMailer::TestHelper

  test "the sign in and sign up pages load" do
    get "/users/sign_in"
    assert_response :success
    get "/users/sign_up"
    assert_response :success
  end

  test "a wrong password shows an alert" do
    user = users(:jo)
    post "/users/sign_in", params: { user: { email: user.email, password: "wrong-password" } }
    assert_response :unprocessable_content
    assert_select "[data-flash=alert]"
  end

  test "a blank or missing email or password signs nobody in, though guests have neither" do
    assert_nil users(:kim).email
    [ {}, { email: "" }, { email: "", password: "" }, { email: "", password: "password123" }, { password: "password123" } ].each do |user|
      post "/users/sign_in", params: { user: }
      assert_response :unprocessable_content
      assert_nil controller.current_user
    end
  end

  test "a password reset with a blank or missing email sends nothing" do
    [ {}, { email: "" } ].each do |user|
      assert_no_emails { post "/users/password", params: { user: } }
      assert_response :unprocessable_content
    end
  end
end
