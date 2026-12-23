require "test_helper"

class FilmTest < ActiveSupport::TestCase
  include EmptyDatabase
  include ActiveJob::TestHelper

  test "verified and unverified scopes split films by tmdb_id" do
    verified = create_film(title: "Hamlet", year: 1996, tmdb_id: "10549")
    unverified = create_film(title: "Vertigo", year: 1958)
    assert_equal [ verified ], Film.verified.to_a
    assert_equal [ unverified ], Film.unverified.to_a
  end

  test "verified? is true only with a tmdb_id" do
    assert create_film(title: "Hamlet", year: 1996, tmdb_id: "10549").verified?
    assert_not create_film(title: "Vertigo", year: 1958).verified?
  end

  test "two verified films may share a title and year" do
    create_film(title: "Hamlet", year: 1996, tmdb_id: "10549")
    second = Film.new(title: "Hamlet", year: 1996, tmdb_id: "999")
    assert second.valid?
    assert second.save
  end

  test "the database allows two verified films with the same title and year" do
    create_film(title: "Hamlet", year: 1996, tmdb_id: "10549")
    assert_nothing_raised { Film.new(title: "Hamlet", year: 1996, tmdb_id: "999").save!(validate: false) }
  end

  test "a verified and an unverified film may share a title and year" do
    create_film(title: "Hamlet", year: 1996, tmdb_id: "10549")
    assert Film.new(title: "Hamlet", year: 1996).save

    Film.delete_all
    create_film(title: "Hamlet", year: 1996)
    assert Film.new(title: "Hamlet", year: 1996, tmdb_id: "10549").save
  end

  test "a verified and an unverified film with no year may share a title" do
    create_film(title: "Dune", year: nil, tmdb_id: "1")
    assert Film.new(title: "Dune", year: nil).save
  end

  test "title is required" do
    film = Film.new
    assert_not film.valid?
    assert_includes film.errors[:title], "can't be blank"
  end

  test "normalized_title is set on create" do
    assert_equal "amelie", create_film(title: "The Amélie", year: 2001).normalized_title
  end

  test "normalized_title follows the title when it changes" do
    film = create_film(title: "Vertigo")
    film.update!(title: "Rear Window")
    assert_equal "rear window", film.reload.normalized_title
  end

  test "the same normalized title and year is invalid" do
    create_film(title: "Vertigo", year: 1958)
    film = Film.new(title: "VERTIGO", year: 1958)
    assert_not film.valid?
    assert_includes film.errors[:normalized_title], "has already been taken"
  end

  test "the same normalized title with different years is fine" do
    create_film(title: "Dune", year: 1984)
    assert Film.new(title: "Dune", year: 2021).valid?
  end

  test "two films with no year and the same normalized title collide" do
    create_film(title: "Dune", year: nil)
    film = Film.new(title: "dune", year: nil)
    assert_not film.valid?
    assert_includes film.errors[:normalized_title], "has already been taken"
  end

  test "the database rejects the same normalized title and year" do
    create_film(title: "Vertigo", year: 1958)
    assert_raises(ActiveRecord::RecordNotUnique) { Film.new(title: "Vertigo", year: 1958).save!(validate: false) }
  end

  test "the database rejects two films with no year and the same normalized title" do
    create_film(title: "Dune", year: nil)
    assert_raises(ActiveRecord::RecordNotUnique) { Film.new(title: "Dune", year: nil).save!(validate: false) }
  end

  test "a film with no year and one with a year can share a normalized title" do
    create_film(title: "Dune", year: nil)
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
    create_film(title: "Vertigo", year: 1958, tmdb_id: "426")
    film = Film.new(title: "Other", year: 2000, tmdb_id: "426")
    assert_not film.valid?
    assert_includes film.errors[:tmdb_id], "has already been taken"
  end

  test "the database rejects a duplicate tmdb_id" do
    create_film(title: "Vertigo", year: 1958, tmdb_id: "426")
    assert_raises(ActiveRecord::RecordNotUnique) { Film.new(title: "Other", year: 2000, tmdb_id: "426").save!(validate: false) }
  end

  test "several films can have no tmdb_id" do
    create_film(title: "One", year: 2000, tmdb_id: nil)
    create_film(title: "Two", year: 2000, tmdb_id: "")
    assert_nothing_raised { create_film(title: "Three", year: 2000, tmdb_id: nil) }
  end

  test "destroying a film removes its identifiers" do
    film = create_film
    FilmIdentifier.create!(film: film, scheme: "odeon", value: "42")
    film.destroy!
    assert_equal 0, FilmIdentifier.count
  end

  test "creating an unverified film queues its lookup" do
    assert_enqueued_with(job: Films::VerifyJob) { create_film(title: "Alien", year: 1979) }
  end

  test "creating a verified film queues nothing" do
    assert_no_enqueued_jobs { create_film(title: "Hamlet", year: 1996, tmdb_id: "10549") }
  end

  test "updating a film queues nothing" do
    film = create_film(title: "Alien", year: 1979)
    clear_enqueued_jobs
    assert_no_enqueued_jobs { film.update!(synopsis: "In space") }
  end

  test "verify queues the TMDB lookup" do
    film = create_film(title: "Alien", year: 1979)
    clear_enqueued_jobs
    assert_enqueued_with(job: Films::VerifyJob, args: [ film ]) { film.verify }
  end

  test "confirm hands the movie to Films::Verify" do
    film = create_film(title: "Alien", year: 1979)
    survivor = create_film(title: "Aliens", year: 1986)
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
    film = create_film(title: "Alien", year: 1979)
    pending = FilmCandidate.create!(film: film, tmdb_id: "1", title: "Alien")
    rejected = FilmCandidate.create!(film: film, tmdb_id: "2", title: "Alien 2", status: "rejected")
    film.dismiss_candidates
    assert_equal "rejected", pending.reload.status
    assert_equal "rejected", rejected.reload.status
    assert_equal 0, film.candidates.pending.count
  end

  test "first_showing is the earliest across releases" do
    film = create_film(title: "Alien", year: 1979)
    cinema = create_cinema
    later = create_showing(release: create_release(film: film), cinema: cinema, starts_at: 3.days.from_now.change(usec: 0))
    earliest = create_showing(release: create_release(film: film), cinema: cinema, starts_at: 1.day.from_now.change(usec: 0))
    assert_equal earliest, film.reload.first_showing
    assert_not_equal later, film.first_showing
  end

  test "first_showing is nil with no showings" do
    assert_nil create_film(title: "Alien", year: 1979).first_showing
  end

  test "first_showing uses preloaded showings" do
    film = create_film(title: "Alien", year: 1979)
    create_showing(release: create_release(film: film))
    loaded = Film.includes(releases: :showings).find(film.id)
    assert_no_queries { loaded.first_showing }
  end

  test "next_showings gives each cinema's next one on any screen, soonest first" do
    film = create_film(title: "Alien", year: 1979)
    release = create_release(film: film)
    slow, quick = create_cinema, create_cinema
    slow_next = create_showing(release: release, cinema: slow, starts_at: 3.days.from_now, premium_screen: true)
    quick_next = create_showing(release: release, cinema: quick, starts_at: 1.day.from_now)
    quick_premium = create_showing(release: release, cinema: quick, starts_at: 2.days.from_now, premium_screen: true)

    assert_equal [ quick_next, slow_next ], film.next_showings.to_a
    assert_equal [ quick_premium, slow_next ], film.next_showings(premium: true).to_a
    assert_equal [ slow_next ], film.next_showings(cinemas: Cinema.where(id: slow)).to_a
  end

  test "next_premium_showings gives each cinema's next one, soonest first" do
    film = create_film(title: "Alien", year: 1979)
    release = create_release(film: film)
    slow, quick = create_cinema, create_cinema
    slow_next = create_showing(release: release, cinema: slow, starts_at: 3.days.from_now, premium_screen: true)
    create_showing(release: release, cinema: slow, starts_at: 4.days.from_now, premium_screen: true)
    create_showing(release: release, cinema: quick, starts_at: 1.day.from_now)
    quick_next = create_showing(release: release, cinema: quick, starts_at: 2.days.from_now, premium_screen: true)
    create_showing(release: create_release(film: create_film(title: "Heat")), cinema: create_cinema, premium_screen: true)

    assert_equal [ quick_next, slow_next ], film.next_premium_showings.to_a
  end

  test "next_premium_showings can be limited to a user's followed cinemas" do
    film = create_film(title: "Alien", year: 1979)
    release = create_release(film: film)
    user = create_user
    followed = create_cinema
    user.follow(followed)
    expected = create_showing(release: release, cinema: followed, premium_screen: true)
    create_showing(release: release, cinema: create_cinema, premium_screen: true)

    assert_equal [ expected ], film.next_premium_showings(cinemas: user.followed_cinemas).to_a
  end

  test "next_premium_showings leaves out inactive cinemas and chains" do
    film = create_film(title: "Alien", year: 1979)
    release = create_release(film: film)
    create_showing(release: release, cinema: create_cinema(active: false), premium_screen: true)
    create_showing(release: release, cinema: create_cinema(chain: create_chain(active: false)), premium_screen: true)

    assert_empty film.next_premium_showings
  end
end
