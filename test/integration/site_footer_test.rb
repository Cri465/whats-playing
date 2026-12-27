require "test_helper"

class SiteFooterTest < ActionDispatch::IntegrationTest
  test "every page ends with one footer crediting TMDB and GeoNames" do
    check = ->(path) do
      get path
      assert_response :success, path
      assert_select "body > footer", count: 1 do
        assert_select "img[alt=TMDB]", count: 1
        assert_select "a[href='https://www.geonames.org/']", count: 1
      end
      assert_select "footer", count: 1
    end
    check.call("/users/sign_in")
    sign_in users(:ada)
    [ "/", "/films", "/films/#{films(:vertigo).id}", "/films/#{films(:vertigo).id}/days", "/cinemas", "/admin/film_reviews" ].each(&check)
  end
end
