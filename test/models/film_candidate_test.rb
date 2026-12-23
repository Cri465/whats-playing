require "test_helper"

class FilmCandidateTest < ActiveSupport::TestCase
  def build(film: films(:alien), **attrs)
    FilmCandidate.new({ film: film, tmdb_id: "1", title: "Dune" }.merge(attrs))
  end

  test "status defaults to pending" do
    assert_equal "pending", build.status
  end

  test "status must be pending or rejected" do
    assert build(status: "rejected").valid?
    assert_not build(status: "approved").valid?
  end

  test "tmdb_id is unique per film" do
    film = films(:vertigo)
    build(film: film).save!
    assert_not build(film: film).valid?
    assert_raises(ActiveRecord::RecordNotUnique) { build(film: film).save!(validate: false) }
  end

  test "the same tmdb_id on two films is fine" do
    build.save!
    assert build(film: films(:vertigo)).valid?
  end

  test "from_movie builds an unsaved candidate from a TMDB movie" do
    movie = tmdb_movie(id: 438631, title: "Dune", year: 2021, runtime: 155, poster_path: "/dune.jpg")
    candidate = FilmCandidate.from_movie(movie)
    assert candidate.new_record?
    assert_nil candidate.film
    assert_equal [ "438631", "Dune", 2021, 155, "/dune.jpg", "pending" ],
      candidate.attributes.values_at("tmdb_id", "title", "year", "runtime_minutes", "poster_path", "status")
  end

  test "awaiting_review lists unverified films with a pending candidate" do
    pending, rejected, verified = films(:alien, :vertigo, :hamlet)
    build(film: pending).save!
    build(film: rejected, status: "rejected").save!
    build(film: verified).save!
    assert_equal [ pending ], Film.awaiting_review.to_a
  end
end
