require "test_helper"

class FilmReviewsTest < ActionDispatch::IntegrationTest
  setup do
    @admin = create_user(admin: true)
    @film = create_film(title: "Solaris", year: nil)
    @film.candidates.create!(tmdb_id: "100", title: "Solaris", year: 1972, runtime_minutes: 167, poster_path: "/solaris72.jpg")
    @film.candidates.create!(tmdb_id: "200", title: "Solaris", year: 2002, runtime_minutes: 99)
  end

  test "non-admins and signed-out visitors get 404" do
    [ nil, create_user ].each do |user|
      sign_in user if user
      get admin_film_reviews_path
      assert_response :not_found
      sign_out user if user
    end
  end

  test "lists films awaiting review with their candidates" do
    odeon = create_chain(name: "ODEON", slug: "odeon-x")
    cinema = create_cinema(chain: odeon)
    create_showing(cinema: cinema, release: create_release(film: @film), starts_at: Time.zone.local(2027, 1, 5, 19))
    rejected = create_film(title: "Rejected Only")
    rejected.candidates.create!(tmdb_id: "300", title: "Nope", status: "rejected")
    verified = create_film(title: "Verified One", tmdb_id: "400")
    sign_in @admin
    get admin_film_reviews_path
    assert_response :success
    assert_select "section[data-film='#{@film.id}']" do
      assert_select "h2", text: "Solaris"
      assert_select "p", text: /ODEON/
      assert_select "p", text: /5 January 2027/
      assert_select "li[data-candidate]", 2
      assert_select "li", text: /Solaris \(1972\).*167 min/m
      assert_select "li", text: /Solaris \(2002\)/
      assert_select "img[src='https://image.tmdb.org/t/p/w92/solaris72.jpg']"
    end
    assert_no_match(/Rejected Only|Verified One/, response.body)
  end

  test "says so when nothing is awaiting review" do
    sign_in @admin
    @film.candidates.update_all(status: "rejected")
    get admin_film_reviews_path
    assert_select "p", text: "Nothing to review."
  end

  test "films with showings come first, oldest first" do
    early = create_film(title: "Early")
    late = create_film(title: "Late")
    [ early, late ].each { |f| f.candidates.create!(tmdb_id: "5#{f.id}", title: f.title) }
    create_showing(release: create_release(film: late), starts_at: 5.days.from_now)
    create_showing(release: create_release(film: early), starts_at: 2.days.from_now)
    sign_in @admin
    get admin_film_reviews_path
    assert_equal [ "Early", "Late", "Solaris" ], css_select("section h2").map(&:text)
  end
end
