require "test_helper"

class FilmTest < ActiveSupport::TestCase
  test "stage broadcasts are known by a cinema's title for them" do
    film = films(:vertigo)
    [ "RBO 2026-27: Swan Lake", "RBO Cinema Season 26-27: Tosca", "Royal Ballet and Opera: Tosca", "The Royal Ballet: Swan Lake",
      "Met Opera 2026-27: Tosca", "National Theatre Live: Hay Fever", "NT Live: Hay Fever", "Bolshoi Ballet: Swan Lake" ].each do |raw_title|
      film.film_aliases.destroy_all
      film.film_aliases.create!(source_chain: chains(:vue), raw_title: "Something else")
      assert_not film.reload.stage_broadcast?
      film.film_aliases.create!(source_chain: chains(:odeon), raw_title: raw_title)
      assert film.reload.stage_broadcast?, raw_title
    end
  end

  test "films that only mention a stage are not stage broadcasts" do
    film = films(:vertigo)
    [ "The Royal Tenenbaums", "A Night at the Met Opera", "National Treasure", "RBOs", "Metropolis" ].each do |raw_title|
      film.film_aliases.destroy_all
      film.film_aliases.create!(source_chain: chains(:odeon), raw_title: raw_title)
      assert_not film.reload.stage_broadcast?, raw_title
    end
  end

  include ActiveJob::TestHelper

  test "verified and unverified scopes split films by tmdb_id" do
    assert_equal [ films(:hamlet) ], Film.verified.to_a
    assert_equal films(:alien, :vertigo).to_set, Film.unverified.to_set
  end

  test "verified? is true only with a tmdb_id" do
    assert films(:hamlet).verified?
    assert_not films(:vertigo).verified?
  end

  test "two verified films may share a title and year" do
    second = Film.new(title: "Hamlet", year: 1996, tmdb_id: "999")
    assert second.valid?
    assert second.save
  end

  test "the database allows two verified films with the same title and year" do
    assert_nothing_raised { Film.new(title: "Hamlet", year: 1996, tmdb_id: "999").save!(validate: false) }
  end

  test "a verified and an unverified film may share a title and year" do
    assert Film.new(title: films(:hamlet).title, year: films(:hamlet).year).save
    assert Film.new(title: films(:vertigo).title, year: films(:vertigo).year, tmdb_id: "426").save
  end

  test "a verified and an unverified film with no year may share a title" do
    Film.create!(title: "Dune", year: nil, tmdb_id: "1")
    assert Film.new(title: "Dune", year: nil).save
  end

  test "title is required" do
    film = Film.new
    assert_not film.valid?
    assert_includes film.errors[:title], "can't be blank"
  end

  test "normalized_title is set on create" do
    assert_equal "amelie", Film.create!(title: "The Amélie", year: 2001).normalized_title
  end

  test "normalized_title follows the title when it changes" do
    film = films(:vertigo)
    film.update!(title: "Rear Window")
    assert_equal "rear window", film.reload.normalized_title
  end

  test "the same normalized title and year is invalid" do
    film = Film.new(title: "VERTIGO", year: 1958)
    assert_not film.valid?
    assert_includes film.errors[:normalized_title], "has already been taken"
  end

  test "the same normalized title with different years is fine" do
    Film.create!(title: "Dune", year: 1984)
    assert Film.new(title: "Dune", year: 2021).valid?
  end

  test "two films with no year and the same normalized title collide" do
    Film.create!(title: "Dune", year: nil)
    film = Film.new(title: "dune", year: nil)
    assert_not film.valid?
    assert_includes film.errors[:normalized_title], "has already been taken"
  end

  test "the database rejects the same normalized title and year" do
    assert_raises(ActiveRecord::RecordNotUnique) { Film.new(title: "Vertigo", year: 1958).save!(validate: false) }
  end

  test "the database rejects two films with no year and the same normalized title" do
    Film.create!(title: "Dune", year: nil)
    assert_raises(ActiveRecord::RecordNotUnique) { Film.new(title: "Dune", year: nil).save!(validate: false) }
  end

  test "a film with no year and one with a year can share a normalized title" do
    Film.create!(title: "Dune", year: nil)
    assert Film.new(title: "Dune", year: 2021).valid?
  end

  test "year 1887 is invalid and 1888 is fine" do
    assert_not Film.new(title: "A", year: 1887).valid?
    assert Film.new(title: "A", year: 1888).valid?
  end

  test "a year more than two years ahead is invalid" do
    this_year = Date.current.year
    assert Film.new(title: "A", year: this_year + 2).valid?
    film = Film.new(title: "A", year: this_year + 3)
    assert_not film.valid?
    assert_not_empty film.errors[:year]
  end

  test "a duplicate tmdb_id is invalid" do
    films(:vertigo).update!(tmdb_id: "426")
    film = Film.new(title: "Other", year: 2000, tmdb_id: "426")
    assert_not film.valid?
    assert_includes film.errors[:tmdb_id], "has already been taken"
  end

  test "the database rejects a duplicate tmdb_id" do
    films(:vertigo).update!(tmdb_id: "426")
    assert_raises(ActiveRecord::RecordNotUnique) { Film.new(title: "Other", year: 2000, tmdb_id: "426").save!(validate: false) }
  end

  test "several films can have no tmdb_id" do
    Film.create!(title: "One", year: 2000, tmdb_id: nil)
    Film.create!(title: "Two", year: 2000, tmdb_id: "")
    assert_nothing_raised { Film.create!(title: "Three", year: 2000, tmdb_id: nil) }
  end

  test "destroying a film removes its identifiers" do
    identifier = FilmIdentifier.create!(film: films(:vertigo), scheme: "odeon", value: "42")
    films(:vertigo).destroy!
    assert_not FilmIdentifier.exists?(identifier.id)
  end

  test "creating an unverified film queues its lookup" do
    assert_enqueued_with(job: Films::VerifyJob) { Film.create!(title: "Dune", year: 2021) }
  end

  test "creating a verified film queues nothing" do
    assert_no_enqueued_jobs { Film.create!(title: "Dune", year: 2021, tmdb_id: "438631") }
  end

  test "updating a film queues nothing" do
    assert_no_enqueued_jobs { films(:alien).update!(synopsis: "In space") }
  end

  test "verify queues the TMDB lookup" do
    assert_enqueued_with(job: Films::VerifyJob, args: [ films(:alien) ]) { films(:alien).verify }
  end

  test "confirm hands the movie to Films::Verify" do
    film = films(:alien)
    survivor = Film.create!(title: "Aliens", year: 1986)
    calls = []
    Films::Verify.define_singleton_method(:call) { |*args| calls << args; survivor }
    begin
      assert_equal survivor, film.confirm(:movie)
    ensure
      Films::Verify.define_singleton_method(:call) { |film, movie| new(film, movie).call }
    end
    assert_equal [ [ film, :movie ] ], calls
  end

  test "dismiss_candidates rejects pending candidates only" do
    film = films(:alien)
    pending = FilmCandidate.create!(film: film, tmdb_id: "1", title: "Alien")
    rejected = FilmCandidate.create!(film: film, tmdb_id: "2", title: "Alien 2", status: "rejected")
    film.dismiss_candidates
    assert_equal "rejected", pending.reload.status
    assert_equal "rejected", rejected.reload.status
    assert_equal 0, film.candidates.pending.count
  end

  test "first_showing is the earliest across releases" do
    film = films(:alien)
    cinema = cinemas(:odeon_hull)
    later = Showing.create!(release: release_of(film), cinema: cinema, starts_at: 3.days.from_now.change(usec: 0))
    earliest = Showing.create!(release: release_of(film), cinema: cinema, starts_at: 1.day.from_now.change(usec: 0))
    assert_equal earliest, film.reload.first_showing
    assert_not_equal later, film.first_showing
  end

  test "first_showing is nil with no showings" do
    assert_nil films(:alien).first_showing
  end

  test "first_showing uses preloaded showings" do
    film = films(:alien)
    Showing.create!(cinema: cinemas(:odeon_hull), release: release_of(film), starts_at: 1.day.from_now)
    loaded = Film.includes(releases: :showings).find(film.id)
    assert_no_queries { loaded.first_showing }
  end

  test "next_showings gives each cinema's next one on any screen, soonest first" do
    film = films(:alien)
    release = release_of(film)
    slow, quick = cinemas(:odeon_hull), cinemas(:vue_hull)
    slow_next = Showing.create!(release: release, cinema: slow, starts_at: 3.days.from_now, premium_screen: true)
    quick_next = Showing.create!(release: release, cinema: quick, starts_at: 1.day.from_now)
    quick_premium = Showing.create!(release: release, cinema: quick, starts_at: 2.days.from_now, premium_screen: true)

    assert_equal [ quick_next, slow_next ], film.next_showings.to_a
    assert_equal [ quick_premium, slow_next ], film.next_showings(premium: true).to_a
    assert_equal [ slow_next ], film.next_showings(cinemas: Cinema.where(id: slow)).to_a
  end

  test "next_premium_showings gives each cinema's next one, soonest first" do
    film = films(:alien)
    release = release_of(film)
    slow, quick = cinemas(:odeon_hull), cinemas(:vue_hull)
    slow_next = Showing.create!(release: release, cinema: slow, starts_at: 3.days.from_now, premium_screen: true)
    Showing.create!(release: release, cinema: slow, starts_at: 4.days.from_now, premium_screen: true)
    Showing.create!(release: release, cinema: quick, starts_at: 1.day.from_now)
    quick_next = Showing.create!(release: release, cinema: quick, starts_at: 2.days.from_now, premium_screen: true)
    Showing.create!(release: releases(:vertigo_rerelease), cinema: cinemas(:vue_leeds), premium_screen: true, starts_at: 1.day.from_now)

    assert_equal [ quick_next, slow_next ], film.next_premium_showings.to_a
  end

  test "next_premium_showings can be limited to a user's followed cinemas" do
    film = films(:alien)
    release = release_of(film)
    user = users(:jo)
    followed = cinemas(:odeon_hull)
    user.follow(followed)
    expected = Showing.create!(release: release, cinema: followed, premium_screen: true, starts_at: 1.day.from_now)
    Showing.create!(release: release, cinema: cinemas(:vue_hull), premium_screen: true, starts_at: 1.day.from_now)

    assert_equal [ expected ], film.next_premium_showings(cinemas: user.followed_cinemas).to_a
  end

  test "next_premium_showings leaves out inactive cinemas and chains" do
    film = films(:alien)
    release = release_of(film)
    [ cinemas(:odeon_hull), cinemas(:vue_hull) ].each do |cinema|
      Showing.create!(release: release, cinema: cinema, starts_at: 1.day.from_now, premium_screen: true)
    end
    assert_equal 2, film.next_premium_showings.to_a.size

    cinemas(:odeon_hull).update!(active: false)
    chains(:vue).update!(active: false)
    assert_empty film.next_premium_showings
  end

  test "poster_url is TMDB's image at the asked width" do
    film = Film.new(poster_path: "/1E5baAaEse26fej7uHcjOgEE2t2.jpg")
    assert_equal "https://image.tmdb.org/t/p/w342/1E5baAaEse26fej7uHcjOgEE2t2.jpg", film.poster_url(342)
  end

  test "poster_url is nil without a usable poster path" do
    [ nil, "x.jpg", "/a/../b.jpg", "//evil.example/a.jpg" ].each do |path|
      assert_nil Film.new(poster_path: path).poster_url(185), path.inspect
    end
  end

  private

  def release_of(film) = film.releases.create!(kind: "wide", starts_on: Date.new(2026, 6, 1))
end
