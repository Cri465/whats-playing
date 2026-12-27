require "test_helper"

class FilmReviewsTest < ActionDispatch::IntegrationTest
  setup do
    @admin = users(:ada)
    @film = Film.create!(title: "Solaris", year: nil)
    @film.candidates.create!(tmdb_id: "100", title: "Solaris", year: 1972, runtime_minutes: 167, poster_path: "/solaris72.jpg")
    @film.candidates.create!(tmdb_id: "200", title: "Solaris", year: 2002, runtime_minutes: 99)
  end

  test "non-admins and signed-out visitors get 404" do
    [ nil, users(:jo) ].each do |user|
      sign_in user if user
      get admin_film_reviews_path
      assert_response :not_found
      post confirm_admin_film_review_path(@film, tmdb_id: "100")
      assert_response :not_found
      post dismiss_admin_film_review_path(@film)
      assert_response :not_found
      assert_not @film.reload.verified?
      assert_equal 2, @film.candidates.pending.count
      sign_out user if user
    end
  end

  test "lists films awaiting review with their candidates" do
    Showing.create!(cinema: cinemas(:odeon_hull), release: Release.create!(film: @film, kind: "wide", starts_on: Date.new(2026, 6, 1)), starts_at: Time.zone.local(2027, 1, 5, 19))
    rejected = Film.create!(title: "Rejected Only", year: 2020)
    rejected.candidates.create!(tmdb_id: "300", title: "Nope", status: "rejected")
    verified = Film.create!(title: "Verified One", year: 2020, tmdb_id: "400")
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

  test "links to each chain's next booking page" do
    release = Release.create!(film: @film, kind: "wide", starts_on: Date.new(2026, 6, 1))
    showing = ->(cinema, starts_at, url, **rest) { Showing.create!(cinema: cinemas(cinema), release: release, starts_at: starts_at, booking_url: url, **rest) }
    travel_to Time.zone.local(2027, 1, 4, 12) do
      showing.(:odeon_hull, Time.zone.local(2027, 1, 3, 19), "https://odeon.test/past")
      showing.(:odeon_hull, Time.zone.local(2027, 1, 5, 19), "https://odeon.test/withdrawn", withdrawn_at: Time.current)
      showing.(:odeon_hull, Time.zone.local(2027, 1, 8, 19), "https://odeon.test/next")
      showing.(:vue_hull, Time.zone.local(2027, 1, 7, 19), "https://vue.test/later")
      showing.(:vue_leeds, Time.zone.local(2027, 1, 6, 19), "https://vue.test/next")
      showing.(:curzon_soho, Time.zone.local(2027, 1, 6, 19), "javascript:alert(1)")
      sign_in @admin
      get admin_film_reviews_path
      links = css_select("section[data-film='#{@film.id}'] a")
      assert_equal [ "https://vue.test/next", "https://odeon.test/next" ], links.map { _1["href"] }
      assert_equal [ "Vue, 6 January 2027", "ODEON, 8 January 2027" ], links.map { _1.text.strip }
      assert_equal [ "_blank" ], links.map { _1["target"] }.uniq
    end
  end

  test "shows each cinema poster once, with the chains using it" do
    shared = "https://posters.test/shared.jpg"
    { odeon: "https://posters.test/odeon.jpg", vue: shared, curzon: shared }.each do |chain, url|
      @film.film_aliases.create!(source_chain: chains(chain), raw_title: "Solaris", poster_url: url)
    end
    @film.film_aliases.create!(source_chain: chains(:odeon), raw_title: "Solaris (2D)", poster_url: "https://posters.test/odeon.jpg")
    @film.film_aliases.create!(source_chain: chains(:vue), raw_title: "Solaris: no poster")
    sign_in @admin
    get admin_film_reviews_path
    figures = css_select("section[data-film='#{@film.id}'] figure")
    assert_equal [ [ shared, "Curzon, Vue" ], [ "https://posters.test/odeon.jpg", "ODEON" ] ],
      figures.map { [ _1.at_css("img")["src"], _1.at_css("figcaption").text.strip ] }
    assert_equal [ "no-referrer" ], figures.map { _1.at_css("img")["referrerpolicy"] }.uniq
  end

  test "a film with no booking pages has no links" do
    sign_in @admin
    get admin_film_reviews_path
    assert_select "section[data-film='#{@film.id}'] a", 0
    assert_select "section[data-film='#{@film.id}'] p", text: /Check/, count: 0
  end

  test "says so when nothing is awaiting review" do
    sign_in @admin
    @film.candidates.update_all(status: "rejected")
    get admin_film_reviews_path
    assert_select "p", text: "Nothing to review."
  end

  test "films with showings come first, oldest first" do
    early = Film.create!(title: "Early", year: 2020)
    late = Film.create!(title: "Late", year: 2020)
    [ early, late ].each { |f| f.candidates.create!(tmdb_id: "5#{f.id}", title: f.title) }
    Showing.create!(cinema: cinemas(:odeon_hull), release: Release.create!(film: late, kind: "wide", starts_on: Date.new(2026, 6, 1)), starts_at: 5.days.from_now)
    Showing.create!(cinema: cinemas(:odeon_hull), release: Release.create!(film: early, kind: "wide", starts_on: Date.new(2026, 6, 1)), starts_at: 2.days.from_now)
    sign_in @admin
    get admin_film_reviews_path
    assert_equal [ "Early", "Late", "Solaris" ], css_select("section h2").map(&:text)
  end

  def fake_with_solaris
    FakeTmdb.new(movies: { 100 => tmdb_movie(id: 100, title: "Solaris", year: 1972, runtime: 167) })
  end

  test "lists a This one button per candidate and a None of these button per film" do
    sign_in @admin
    get admin_film_reviews_path
    assert_select "form[action*='tmdb_id=100']", 1
    assert_select "form[action*='tmdb_id=200']", 1
    assert_select "button", text: "This one", count: 2
    assert_select "button", text: "None of these", count: 1
    assert_select "form[action*='/confirm']", 2
    assert_select "form[action$='/dismiss']", 1
  end

  test "This one verifies the film as that candidate" do
    sign_in @admin
    with_tmdb(fake_with_solaris) do
      post confirm_admin_film_review_path(@film, tmdb_id: "100")
    end
    assert_redirected_to admin_film_reviews_path
    assert_equal "100", @film.reload.tmdb_id
    assert_equal [ "Solaris", 1972 ], [ @film.title, @film.year ]
    assert_equal 0, @film.candidates.count
    follow_redirect!
    assert_select "[data-flash=notice]", text: "Verified as Solaris (1972)"
  end

  test "a tmdb id that is not a pending candidate changes nothing" do
    @film.candidates.create!(tmdb_id: "300", title: "Old", status: "rejected")
    fake = FakeTmdb.new(movies: { 300 => tmdb_movie(id: 300, title: "Old", year: 1990), 999 => tmdb_movie(id: 999, title: "Forged", year: 2000) })
    sign_in @admin
    with_tmdb(fake) do
      [ "999", "300" ].each do |id|
        post confirm_admin_film_review_path(@film, tmdb_id: id)
        assert_redirected_to admin_film_reviews_path
        assert_equal "That film is no longer awaiting review.", flash[:alert]
      end
    end
    assert_not @film.reload.verified?
    assert_equal "Solaris", @film.title
    assert_equal 2, @film.candidates.pending.count
    assert_empty fake.calls
  end

  test "a film verified in the meantime changes nothing" do
    @film.update!(tmdb_id: "555", title: "Already")
    fake = fake_with_solaris
    sign_in @admin
    with_tmdb(fake) { post confirm_admin_film_review_path(@film, tmdb_id: "100") }
    assert_redirected_to admin_film_reviews_path
    assert_equal "That film is no longer awaiting review.", flash[:alert]
    assert_equal [ "555", "Already" ], [ @film.reload.tmdb_id, @film.title ]
    assert_empty fake.calls
  end

  test "a TMDB failure changes nothing" do
    [ Tmdb::Error, Tmdb::Unauthorized ].each do |error|
      fake = fake_with_solaris
      fake.fail_with(error)
      sign_in @admin
      with_tmdb(fake) { post confirm_admin_film_review_path(@film, tmdb_id: "100") }
      assert_redirected_to admin_film_reviews_path
      assert_equal "TMDB could not be reached, so nothing changed.", flash[:alert]
      assert_not @film.reload.verified?
      assert_equal 2, @film.candidates.pending.count
    end
  end

  test "None of these rejects the candidates and the film leaves the list" do
    sign_in @admin
    post dismiss_admin_film_review_path(@film)
    assert_redirected_to admin_film_reviews_path
    assert_equal 2, @film.candidates.rejected.count
    assert_not @film.reload.verified?
    follow_redirect!
    assert_select "[data-flash=notice]", text: "Solaris left unverified."
    assert_select "section[data-film]", 0
  end

  # Verifies the film's row itself before answering, as a concurrent job or admin would.
  class VerifyingFakeTmdb < FakeTmdb
    def initialize(film_id, **)
      super(**)
      @film_id = film_id
    end

    def movie(id)
      Film.where(id: @film_id).update_all(tmdb_id: "555", title: "Already")
      super
    end
  end

  test "a film verified while TMDB was asked changes nothing" do
    fake = VerifyingFakeTmdb.new(@film.id, movies: { 100 => tmdb_movie(id: 100, title: "Solaris", year: 1972) })
    sign_in @admin
    with_tmdb(fake) { post confirm_admin_film_review_path(@film, tmdb_id: "100") }
    assert_redirected_to admin_film_reviews_path
    assert_equal "That film is no longer awaiting review.", flash[:alert]
    assert_equal [ "555", "Already" ], [ @film.reload.tmdb_id, @film.title ]
  end

  test "a candidate TMDB now describes invalidly changes nothing" do
    fake = FakeTmdb.new(movies: { 100 => tmdb_movie(id: 100, title: "Solaris", year: 3000) })
    sign_in @admin
    with_tmdb(fake) { post confirm_admin_film_review_path(@film, tmdb_id: "100") }
    assert_redirected_to admin_film_reviews_path
    assert_equal "That film is no longer awaiting review.", flash[:alert]
    assert_not @film.reload.verified?
  end

  test "confirm and dismiss for a film merged away redirect with an alert" do
    gone = Film.create!(title: "Gone", year: 2020)
    gone.destroy!
    sign_in @admin
    assert_no_difference -> { Film.count } do
      with_tmdb(fake_with_solaris) { post confirm_admin_film_review_path(gone, tmdb_id: "100") }
      assert_redirected_to admin_film_reviews_path
      assert_equal "That film is no longer awaiting review.", flash[:alert]
      post dismiss_admin_film_review_path(gone)
      assert_redirected_to admin_film_reviews_path
      assert_equal "That film is no longer awaiting review.", flash[:alert]
    end
  end
end
