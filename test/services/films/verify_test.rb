require "test_helper"

class Films::VerifyTest < ActiveSupport::TestCase
  # One-shot: runs just before the film's validations, after Verify has looked for a holder of
  # the tmdb id. A no-op unless Thread.current[:before_validation_hook] is set.
  Film.before_validation do
    if (hook = Thread.current[:before_validation_hook])
      Thread.current[:before_validation_hook] = nil
      hook.call
    end
  end

  test "raises RecordNotUnique when another film takes the tmdb id after the holder lookup" do
    film = films(:vertigo)
    movie = tmdb_movie(id: 426, title: "Vertigo", year: 1958)
    Thread.current[:before_validation_hook] = -> { Film.create!(title: "Other", year: 1958, tmdb_id: "426") }

    assert_raises(ActiveRecord::RecordNotUnique) { Films::Verify.call(film, movie) }
  ensure
    Thread.current[:before_validation_hook] = nil
  end

  test "other validation failures are raised unchanged" do
    film = films(:vertigo)
    movie = tmdb_movie(id: 426, title: "Vertigo", year: 3000)

    assert_raises(ActiveRecord::RecordInvalid) { Films::Verify.call(film, movie) }
  end

  test "sets the tmdb id and TMDB's fields" do
    film = Film.create!(title: "Dune Part Three", year: 2026, runtime_minutes: 150, certificate: "12A", synopsis: nil)
    movie = tmdb_movie(id: 1, title: "Dune: Part Three", year: 2026, runtime: 158, overview: "Sand.", certificate: "12")

    result = Films::Verify.call(film, movie)

    assert_equal film, result
    film.reload
    assert_equal "1", film.tmdb_id
    assert_equal [ "Dune: Part Three", 2026, 158, "12", "Sand." ],
      [ film.title, film.year, film.runtime_minutes, film.certificate, film.synopsis ]
    assert_equal Films::TitleNormalizer.call("Dune: Part Three").title, film.normalized_title
    assert_not_nil film.tmdb_checked_at
  end

  test "keeps our values where TMDB has none" do
    film = Film.create!(title: "Dune", year: 2021, runtime_minutes: 155, certificate: "12A", synopsis: "Ours")
    movie = tmdb_movie(id: 2, title: "Dune", year: nil, runtime: nil, overview: nil, certificate: nil)

    Films::Verify.call(film, movie)

    film.reload
    assert_equal [ 2021, 155, "12A", "Ours", "2" ],
      [ film.year, film.runtime_minutes, film.certificate, film.synopsis, film.tmdb_id ]
  end

  test "saves TMDB's poster" do
    film = films(:vertigo)
    Films::Verify.call(film, tmdb_movie(id: 426, title: "Vertigo", year: 1958, poster_path: "/vertigo.jpg"))
    assert_equal "/vertigo.jpg", film.reload.poster_path
  end

  test "keeps our poster where TMDB has none" do
    film = films(:vertigo)
    film.update!(poster_path: "/ours.jpg")
    Films::Verify.call(film, tmdb_movie(id: 426, title: "Vertigo", year: 1958, poster_path: nil))
    assert_equal "/ours.jpg", film.reload.poster_path
  end

  test "merges into the film that already holds the tmdb id" do
    verified = Film.create!(title: "Elf", year: 2003, tmdb_id: "10719")
    film = Film.create!(title: "Elf", year: nil)
    release = Release.create!(film: film, kind: "wide", starts_on: Date.new(2026, 6, 1))
    identifier = FilmIdentifier.create!(film: film, scheme: "odeon", value: "42")
    film_alias = FilmAlias.create!(film: film, source_chain: chains(:odeon), raw_title: "ELF")

    result = Films::Verify.call(film, tmdb_movie(id: 10719, title: "Elf", year: 2003))

    assert_equal verified, result
    assert_equal verified, release.reload.film
    assert_equal verified, identifier.reload.film
    assert_equal verified, film_alias.reload.film
    assert_not Film.exists?(film.id)
  end

  test "clears the film's candidates" do
    film = films(:vertigo)
    FilmCandidate.create!(film: film, tmdb_id: "9", title: "Vertigo")
    Films::Verify.call(film, tmdb_movie(id: 3, title: "Vertigo", year: 1958))
    assert_empty FilmCandidate.where(film_id: film.id)
  end

  test "keeps the film's chain ids and aliases so the matcher finds it again" do
    chain = chains(:odeon)
    film = Film.create!(title: "Dune Part Three", year: nil)
    FilmIdentifier.create!(film: film, scheme: "odeon", value: "77")
    FilmAlias.create!(film: film, source_chain: chain, raw_title: "Dune Part Three")

    Films::Verify.call(film, tmdb_movie(id: 4, title: "Dune: Part Three", year: 2026))

    assert_equal [ [ "odeon", "77" ] ], film.identifiers.pluck(:scheme, :value)
    result = Films::Matcher.call(raw_title: "Dune Part Three", chain: chain)
    assert_equal film, result.film
    assert result.film.verified?
  end

  test "badges old wide releases as re-releases" do
    film = Film.create!(title: "Elf", year: nil)
    old = Release.create!(film: film, kind: "wide", starts_on: Date.new(2026, 12, 1))
    recent = Release.create!(film: film, kind: "wide", starts_on: Date.new(2004, 12, 1))
    special = Release.create!(film: film, kind: "special", starts_on: Date.new(2026, 12, 2))
    preview = Release.create!(film: film, kind: "preview", starts_on: Date.new(2026, 12, 3))

    Films::Verify.call(film, tmdb_movie(id: 10719, title: "Elf", year: 2003))

    assert_equal "re_release", old.reload.kind
    assert_equal "wide", recent.reload.kind
    assert_equal "special", special.reload.kind
    assert_equal "preview", preview.reload.kind
  end

  test "badges releases moved in by a merge" do
    verified = Film.create!(title: "Elf", year: 2003, tmdb_id: "10719")
    film = Film.create!(title: "Elf", year: nil)
    release = Release.create!(film: film, kind: "wide", starts_on: Date.new(2026, 12, 1))

    Films::Verify.call(film, tmdb_movie(id: 10719, title: "Elf", year: 2003))

    assert_equal verified, release.reload.film
    assert_equal "re_release", release.kind
  end

  test "raises AlreadyVerified for a film verified since it was loaded, keeping that verification" do
    stale = films(:vertigo)
    Films::Verify.call(Film.find(stale.id), tmdb_movie(id: 426, title: "Vertigo", year: 1958))

    assert_raises(Films::Verify::AlreadyVerified) do
      Films::Verify.call(stale, tmdb_movie(id: 999, title: "Vertigo Remake", year: 1958))
    end

    fresh = Film.find(stale.id)
    assert_equal [ "426", "Vertigo" ], [ fresh.tmdb_id, fresh.title ]
  end

  test "locks the film row" do
    film = films(:vertigo)
    queries = []
    ActiveSupport::Notifications.subscribed(->(*, payload) { queries << payload[:sql] }, "sql.active_record") do
      Films::Verify.call(film, tmdb_movie(id: 426, title: "Vertigo", year: 1958))
    end
    assert queries.any? { _1.match?(/FOR UPDATE/) }, "expected a SELECT ... FOR UPDATE"
  end
end
