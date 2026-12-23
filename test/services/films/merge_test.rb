require "test_helper"

class Films::MergeTest < ActiveSupport::TestCase
  setup do
    @from = Film.create!(title: "Elf", year: nil)
    @into = Film.create!(title: "Elf", year: 2003, tmdb_id: "10719")
  end

  test "moves releases with their showings, identifiers, aliases and follows, then deletes the film" do
    release = Release.create!(film: @from, kind: "wide", starts_on: Date.new(2026, 6, 1))
    showing = Showing.create!(cinema: cinemas(:odeon_hull), release: release, starts_at: 1.day.from_now)
    identifier = FilmIdentifier.create!(film: @from, scheme: "odeon", value: "42")
    film_alias = FilmAlias.create!(film: @from, source_chain: chains(:odeon), raw_title: "ELF")
    follow = UserFilm.create!(user: users(:jo), film: @from)

    assert_equal @into, Films::Merge.call(from: @from, into: @into)

    assert_equal @into, release.reload.film
    assert_equal release, showing.reload.release
    assert_equal @into, identifier.reload.film
    assert_equal @into, film_alias.reload.film
    assert_equal @into, follow.reload.film
    assert_not Film.exists?(@from.id)
  end

  test "drops a follow the target's user already has" do
    user = users(:jo)
    UserFilm.create!(user: user, film: @from)
    UserFilm.create!(user: user, film: @into)

    Films::Merge.call(from: @from, into: @into)

    assert_equal [ @into.id ], UserFilm.where(user: user).pluck(:film_id)
  end

  test "deletes the merged film's candidates" do
    candidate = FilmCandidate.create!(film: @from, tmdb_id: "1", title: "Elf")
    Films::Merge.call(from: @from, into: @into)
    assert_not FilmCandidate.exists?(candidate.id)
  end

  test "rolls back everything when a step fails" do
    release = Release.create!(film: @from, kind: "wide", starts_on: Date.new(2026, 6, 1))
    identifier = FilmIdentifier.create!(film: @from, scheme: "odeon", value: "42")
    film_alias = FilmAlias.create!(film: @from, source_chain: chains(:odeon), raw_title: "ELF")
    Film.where(id: @into.id).delete_all

    assert_raises(ActiveRecord::InvalidForeignKey) { Films::Merge.call(from: @from, into: @into) }

    assert Film.exists?(@from.id)
    assert_equal @from, release.reload.film
    assert_equal @from, identifier.reload.film
    assert_equal @from, film_alias.reload.film
  end

  test "locks the merged film's row" do
    queries = []
    ActiveSupport::Notifications.subscribed(->(*, payload) { queries << payload[:sql] }, "sql.active_record") do
      Films::Merge.call(from: @from, into: @into)
    end
    assert queries.any? { _1.match?(/FOR UPDATE/) }, "expected a SELECT ... FOR UPDATE"
  end
end
