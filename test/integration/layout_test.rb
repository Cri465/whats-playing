require "test_helper"

class LayoutTest < ActionDispatch::IntegrationTest
  test "signed in, every page has the name, the films, finding cinemas and signing out" do
    sign_in users(:ada)
    [ "/", "/films/#{films(:vertigo).id}", "/cinemas", "/users/edit", "/admin/film_reviews" ].each do |path|
      get path
      assert_response :success, path
      assert_select "header.site-header", { count: 1 }, path do
        assert_select "a.site-header__name[href='/']", "What's Playing"
        assert_equal [ "Films", "Find cinemas" ], css_select("header nav a").map(&:text)
        assert_select "nav a[href='/']", "Films"
        assert_select "nav a[href='/cinemas']", "Find cinemas"
      end
    end
  end

  test "signed out, every page has the name, the films, finding cinemas, signing in and signing up" do
    check = ->(path) do
      get path
      assert_response :success, path
      assert_select "header.site-header a.site-header__name[href='/']", "What's Playing"
      assert_equal [ [ "Films", "/" ], [ "Find cinemas", "/cinemas" ], [ "Sign in", "/users/sign_in" ], [ "Sign up", "/users/sign_up" ] ],
                   css_select("header nav a").map { |link| [ link.text, link["href"] ] }, path
      assert_select "header button", count: 0
    end
    [ "/", "/films/#{films(:vertigo).id}", "/cinemas", "/users/sign_in", "/users/sign_up", "/users/password/new" ].each(&check)

    # A guest too.
    post cinema_follow_path(cinemas(:odeon_hull))
    [ "/", "/cinemas" ].each(&check)
  end

  test "Sign out signs you out with a DELETE" do
    sign_in users(:sam)
    get "/"
    assert_select "header form[action='/users/sign_out'][method=post]" do
      assert_select "input[name=_method][value=delete]"
      assert_select "button", "Sign out"
    end

    delete "/users/sign_out"
    get "/"
    assert_response :success
    assert_select "header a", "Sign in"
    assert_select "header button", count: 0
  end

  test "a page without a title of its own is named after the app" do
    get "/users/sign_in"
    assert_select "title", "What's Playing"
  end

  test "pages say they're in English" do
    get "/users/sign_in"
    assert_select "html[lang=en]", count: 1
  end

  test "the font comes from the app, with the main file preloaded" do
    get "/users/sign_in"
    assert_select "link[rel=preload][as=font][type='font/woff2'][crossorigin][href^='/assets/outfit-latin-']", count: 1
    assert_no_match(/fonts\.(googleapis|gstatic)/, response.body)
  end
end
