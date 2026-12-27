require "test_helper"

class Films::TmdbMatchTest < ActiveSupport::TestCase
  def match(film, searches)
    @fake = FakeTmdb.new(searches: searches)
    Films::TmdbMatch.call(film, client: @fake)
  end

  test "a single exact title with matching year is clear" do
    film = Film.create!(title: "Dune: Part Three", year: 2026, runtime_minutes: 160)
    part_three = tmdb_movie(id: 1, title: "Dune: Part Three", year: 2026, runtime: 158)
    result = match(film, "Dune: Part Three" => [ part_three, tmdb_movie(id: 2, title: "Dune", year: 2021) ])
    assert_equal :clear, result.outcome
    assert_equal 1, result.movie.id
    assert_empty result.candidates
  end

  test "a yearless film is clear on runtime" do
    film = Film.create!(title: "Elf", year: nil, runtime_minutes: 97)
    result = match(film, "Elf" => [ tmdb_movie(id: 1, title: "Elf", year: 2003, runtime: 97), tmdb_movie(id: 2, title: "Elf", year: 2017, runtime: 9) ])
    assert_equal :clear, result.outcome
    assert_equal 1, result.movie.id
  end

  test "a yearless film ignores candidates with nothing to compare" do
    film = Film.create!(title: "Elf", year: nil, runtime_minutes: 97)
    result = match(film, "Elf" => [ tmdb_movie(id: 1, title: "Elf", year: 2003, runtime: 97), tmdb_movie(id: 2, title: "The Elf", year: 2025, runtime: nil) ])
    assert_equal :clear, result.outcome
    assert_equal 1, result.movie.id
  end

  test "a dated film is clear when TMDB has no runtime" do
    film = Film.create!(title: "Dune: Part Three", year: 2026, runtime_minutes: 160)
    result = match(film, "Dune: Part Three" => [ tmdb_movie(id: 1, title: "Dune: Part Three", year: 2026, runtime: nil) ])
    assert_equal :clear, result.outcome
    assert_equal 1, result.movie.id
  end

  test "a lone candidate with nothing to compare is borderline" do
    film = Film.create!(title: "Elf", year: nil, runtime_minutes: 97)
    result = match(film, "Elf" => [ tmdb_movie(id: 1, title: "The Elf", year: 2025, runtime: nil) ])
    assert_equal :borderline, result.outcome
    assert_equal [ 1 ], result.candidates.map(&:id)
  end

  test "runtimes within ten minutes agree" do
    film = Film.create!(title: "Hexed", year: 2026, runtime_minutes: 109)
    result = match(film, "Hexed" => [ tmdb_movie(id: 1, title: "Hexed", year: 2026, runtime: 103) ])
    assert_equal :clear, result.outcome
    assert_equal 1, result.movie.id
  end

  test "runtimes eleven minutes apart disagree" do
    film = Film.create!(title: "Hexed", year: 2026, runtime_minutes: 114)
    result = match(film, "Hexed" => [ tmdb_movie(id: 1, title: "Hexed", year: 2026, runtime: 103) ])
    assert_equal :borderline, result.outcome
    assert_equal [ 1 ], result.candidates.map(&:id)
  end

  test "a title-only match is never clear" do
    film = Film.create!(title: "Elf", year: nil)
    result = match(film, "Elf" => [ tmdb_movie(id: 1, title: "Elf") ])
    assert_equal :borderline, result.outcome
    assert_nil result.movie
    assert_equal [ 1 ], result.candidates.map(&:id)
  end

  test "the only exact runtime wins over a near one" do
    film = Film.create!(title: "Labyrinth", year: nil, runtime_minutes: 101)
    result = match(film, "Labyrinth" => [ tmdb_movie(id: 1, title: "Labyrinth", year: 2025, runtime: 94), tmdb_movie(id: 2, title: "Labyrinth", year: 1986, runtime: 101) ])
    assert_equal :clear, result.outcome
    assert_equal 2, result.movie.id
    assert_empty result.candidates
  end

  test "two exact runtimes are borderline" do
    film = Film.create!(title: "Labyrinth", year: nil, runtime_minutes: 101)
    result = match(film, "Labyrinth" => [ tmdb_movie(id: 1, title: "Labyrinth", year: 2025, runtime: 101), tmdb_movie(id: 2, title: "Labyrinth", year: 1986, runtime: 101) ])
    assert_equal :borderline, result.outcome
    assert_equal [ 1, 2 ], result.candidates.map(&:id)
  end

  test "an exact runtime doesn't excuse a wrong year" do
    film = Film.create!(title: "Labyrinth", year: 2025, runtime_minutes: 101)
    result = match(film, "Labyrinth" => [ tmdb_movie(id: 1, title: "Labyrinth", year: 1986, runtime: 101), tmdb_movie(id: 2, title: "Labyrinth", year: 2025, runtime: 94) ])
    assert_equal :clear, result.outcome
    assert_equal 2, result.movie.id
  end

  test "two unknown runtimes are not an exact match" do
    film = Film.create!(title: "Hamlet", year: 1996)
    result = match(film, "Hamlet" => [ tmdb_movie(id: 1, title: "Hamlet", year: 1996, runtime: nil), tmdb_movie(id: 2, title: "Hamlet", year: 1996, runtime: 240) ])
    assert_equal :borderline, result.outcome
    assert_equal [ 1, 2 ], result.candidates.map(&:id)
  end

  test "two candidates that both nearly agree are borderline" do
    film = Film.create!(title: "Hamlet", year: 1996, runtime_minutes: 241)
    result = match(film, "Hamlet" => [ tmdb_movie(id: 1, title: "Hamlet", year: 1996, runtime: 242), tmdb_movie(id: 2, title: "Hamlet", year: 1996, runtime: 240) ])
    assert_equal :borderline, result.outcome
    assert_equal [ 1, 2 ], result.candidates.map(&:id)
  end

  test "a stage broadcast is never clear" do
    film = Film.create!(title: "Götterdämmerung", year: nil, runtime_minutes: 350)
    film.film_aliases.create!(source_chain: chains(:odeon), raw_title: "RBO Cinema Season 2026-27: Gotterdammerung")
    result = match(film, "Götterdämmerung" => [ tmdb_movie(id: 1, title: "Götterdämmerung", year: 2012, runtime: 350) ])
    assert_equal :borderline, result.outcome
    assert_nil result.movie
    assert_equal [ 1 ], result.candidates.map(&:id)
  end

  test "a year two out disagrees" do
    film = Film.create!(title: "Dune", year: 2026, runtime_minutes: 100)
    result = match(film, "Dune" => [ tmdb_movie(id: 1, title: "Dune", year: 2024, runtime: 100) ])
    assert_equal :borderline, result.outcome
    assert_equal [ 1 ], result.candidates.map(&:id)
  end

  test "a year one out agrees" do
    film = Film.create!(title: "Dune", year: 2026, runtime_minutes: 100)
    result = match(film, "Dune" => [ tmdb_movie(id: 1, title: "Dune", year: 2025, runtime: 100) ])
    assert_equal :clear, result.outcome
  end

  test "the original title counts" do
    film = Film.create!(title: "Le Fabuleux Destin d'Amélie Poulain", year: 2001, runtime_minutes: 122)
    amelie = tmdb_movie(id: 1, title: "Amélie", original_title: "Le Fabuleux Destin d'Amélie Poulain", year: 2001, runtime: 122)
    result = match(film, "Le Fabuleux Destin d'Amélie Poulain" => [ amelie ])
    assert_equal :clear, result.outcome
    assert_equal 1, result.movie.id
  end

  test "a close title is borderline" do
    film = Film.create!(title: "Guardians of the Galaxy Volume", year: 2023, runtime_minutes: 150)
    close = tmdb_movie(id: 1, title: "Guardians of the Galaxy Volume Three", year: 2023, runtime: 150)
    assert_operator Films::TmdbMatch.new(film, client: nil).send(:similarity, "guardians of the galaxy volume three"), :>=, 0.85
    result = match(film, "Guardians of the Galaxy Volume" => [ close ])
    assert_equal :borderline, result.outcome
    assert_equal [ 1 ], result.candidates.map(&:id)
  end

  test "nothing alike is none" do
    film = Film.create!(title: "Festive Fun with Peppa Cinema Experience", year: 2026)
    result = match(film, "Festive Fun with Peppa Cinema Experience" => [ tmdb_movie(id: 1, title: "Peppa Pig: The Golden Boots", year: 2015) ])
    assert_equal :none, result.outcome
    assert_nil result.movie
    assert_empty result.candidates
  end

  test "details are fetched for at most five results" do
    film = Film.create!(title: "Hamlet", year: 1996)
    movies = (1..8).map { tmdb_movie(id: _1, title: "Hamlet", year: 1996) }
    match(film, "Hamlet" => movies)
    assert_equal 5, @fake.calls.count { _1.first == :movie }
  end

  test "a wrong year in our record falls back to a yearless search" do
    film = Film.create!(title: "Elf", year: 2026, runtime_minutes: 97)
    result = match(film, [ "Elf", 2026 ] => [], "Elf" => [ tmdb_movie(id: 1, title: "Elf", year: 2003, runtime: 97) ])
    assert_equal [ [ :search, "Elf", 2026 ], [ :search, "Elf", nil ] ], @fake.calls.first(2)
    assert_equal :borderline, result.outcome
  end

  test "at most three candidates" do
    film = Film.create!(title: "Hamlet", year: 1996, runtime_minutes: 240)
    movies = (1..5).map { tmdb_movie(id: _1, title: "Hamlet", year: 1996, runtime: 240) }
    result = match(film, "Hamlet" => movies)
    assert_equal :borderline, result.outcome
    assert_equal [ 1, 2, 3 ], result.candidates.map(&:id)
  end
end
