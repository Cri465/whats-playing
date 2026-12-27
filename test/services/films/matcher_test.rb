require "test_helper"

class Films::MatcherTest < ActiveSupport::TestCase
  setup { @chain = chains(:odeon) }

  def match(raw_title, film_data: nil) = Films::Matcher.call(raw_title: raw_title, chain: @chain, film_data: film_data)

  def film_data(**attrs) = Scrapers::FilmData.new(**attrs)

  def identify(film, scheme, value) = film.identifiers.create!(scheme: scheme, value: value)

  test "matches a title and year" do
    film = Film.create!(title: "Dune", year: 2021)
    Film.create!(title: "Dune", year: 1984)
    assert_equal film, match("Dune (2021)").film
  end

  test "keeps the chain's poster with its title for the film" do
    result = match("Vertigo", film_data: film_data(title: "Vertigo", poster_url: "https://odeon.test/1.jpg"))
    assert_equal "https://odeon.test/1.jpg", result.film_alias.reload.poster_url
  end

  test "a poster is updated for a title already known, and kept when the listing has none" do
    match("Vertigo")
    match("Vertigo", film_data: film_data(title: "Vertigo", poster_url: "https://odeon.test/2.jpg"))
    assert_equal "https://odeon.test/2.jpg", FilmAlias.find_by!(raw_title: "Vertigo").poster_url
    match("Vertigo", film_data: film_data(title: "Vertigo"))
    assert_equal "https://odeon.test/2.jpg", FilmAlias.find_by!(raw_title: "Vertigo").poster_url
  end

  test "an unusable poster address is ignored" do
    result = match("Vertigo", film_data: film_data(title: "Vertigo", poster_url: "javascript:alert(1)"))
    assert_equal films(:vertigo), result.film
    assert_nil result.film_alias.reload.poster_url
  end

  test "matches the title alone when one film has it" do
    film = films(:vertigo)
    assert_equal film, match("VERTIGO").film
  end

  test "returns the normalized title" do
    result = match("Vertigo (1958) 4K")
    assert_equal "vertigo", result.normalized.title
    assert_equal 1958, result.normalized.year
    assert_equal [ "4K" ], result.normalized.tokens
  end

  test "two films with the title and no year in the title give none" do
    Film.create!(title: "Dune", year: 1984)
    Film.create!(title: "Dune", year: 2021)
    assert_nil match("Dune").film
  end

  test "a film of unknown year and one of known year with the title give none" do
    Film.create!(title: "Dune", year: nil)
    Film.create!(title: "Dune", year: 2021)
    assert_nil match("Dune").film
  end

  test "a title with a year doesn't match a film of a different year" do
    Film.create!(title: "Dune", year: 2021)
    assert_nil match("Dune (1984)").film
  end

  test "a title with a year matches a film of unknown year" do
    film = Film.create!(title: "Dune", year: nil)
    assert_equal film, match("Dune (1984)").film
  end

  test "a title with a year prefers the film of that year over one of unknown year" do
    Film.create!(title: "Dune", year: nil)
    film = Film.create!(title: "Dune", year: 1984)
    assert_equal film, match("Dune (1984)").film
  end

  test "a blank title gives none" do
    [ nil, "", "  ", "(1958)" ].each { |raw| assert_nil match(raw).film, raw.inspect }
  end

  test "a match records an alias with confidence 1.0" do
    film = films(:vertigo)
    result = match("Vertigo (1958)")
    film_alias = FilmAlias.sole
    assert_equal film_alias, result.film_alias
    assert_equal [ "Vertigo (1958)", @chain, film, 1.0 ], film_alias.values_at(:raw_title, :source_chain, :film, :confidence)
  end

  test "a miss records an unmatched alias with confidence 0" do
    result = match("Unknown")
    assert_nil result.film
    film_alias = FilmAlias.sole
    assert_equal film_alias, result.film_alias
    assert_equal [ "Unknown", @chain, nil, 0.0 ], film_alias.values_at(:raw_title, :source_chain, :film, :confidence)
  end

  test "repeating a miss adds no second alias" do
    match("Unknown")
    assert_no_difference "FilmAlias.count" do
      assert_nil match("Unknown").film
    end
  end

  test "a repeated miss finds the film once it exists, on the same alias" do
    match("Unknown")
    film = Film.create!(title: "Unknown", year: 2000)
    assert_no_difference "FilmAlias.count" do
      assert_equal film, match("Unknown").film
    end
    assert_equal [ film, 1.0 ], FilmAlias.sole.values_at(:film, :confidence)
  end

  test "an existing matched alias is used even when the film's title has changed" do
    film = films(:vertigo)
    match("Vertigo")
    film.update!(title: "Rear Window")
    result = match("Vertigo")
    assert_equal film, result.film
    assert_equal FilmAlias.sole, result.film_alias
  end

  test "an alias whose film was deleted is retried" do
    match("Vertigo")
    films(:vertigo).destroy!
    replacement = Film.create!(title: "Vertigo", year: 1958)
    assert_equal replacement, match("Vertigo").film
    assert_equal 1, FilmAlias.count
  end

  test "another chain's alias isn't used" do
    film = films(:vertigo)
    FilmAlias.create!(raw_title: "Showing Title", source_chain: chains(:vue), film: film)
    assert_nil match("Showing Title").film
    assert_equal 2, FilmAlias.count
  end

  test "a blank title records nothing" do
    assert_no_difference "FilmAlias.count" do
      [ nil, "", "  ", "(1958)" ].each { |raw| match(raw) }
    end
  end

  test "a close misspelling matches, saving the score as the alias's confidence" do
    film = Film.create!(title: "Eternal Sunshine of the Spotless Mind", year: 2004)
    result = match("Eternal Sunshine of the Spotless Min")
    assert_equal film, result.film
    assert_equal result.film_alias, FilmAlias.sole
    assert_operator result.film_alias.confidence, :>=, 0.85
    assert_operator result.film_alias.confidence, :<, 1
  end

  test "a similar title found once is remembered" do
    film = Film.create!(title: "Eternal Sunshine of the Spotless Mind", year: 2004)
    match("Eternal Sunshine of the Spotless Min")
    film.update!(title: "Something Else")
    assert_equal film, match("Eternal Sunshine of the Spotless Min").film
  end

  test "Aliens doesn't match Alien" do
    assert_equal films(:alien), match("Alien").film
    assert_nil match("Aliens").film
  end

  test "Rocky II doesn't match Rocky III" do
    Film.create!(title: "Rocky III", year: 1982)
    assert_nil match("Rocky II").film
  end

  test "numbers are compared by value across digits, Roman numerals and words" do
    film = Film.create!(title: "Lord of the Rings the Return of the King Part 2", year: nil)
    assert_equal film, match("Lord of the Rings the Return of the King Part II").film
    assert_equal film, match("Lord of the Rings the Return of the King Part Two").film
    assert_nil match("Lord of the Rings the Return of the King Part III").film
    assert_nil match("Lord of the Rings the Return of the King Part 3").film
  end

  test "a misspelling with a year doesn't match a film of another year" do
    Film.create!(title: "Eternal Sunshine of the Spotless Mind", year: 2004)
    assert_nil match("Eternal Sunshine of the Spotless Min (1999)").film
  end

  test "a misspelling matches nothing when two films share the real title" do
    Film.create!(title: "Eternal Sunshine of the Spotless Mind", year: 2004)
    Film.create!(title: "Eternal Sunshine of the Spotless Mind", year: 1999)
    assert_nil match("Eternal Sunshine of the Spotless Min").film
  end

  test "a misspelling with a year picks the film of that year" do
    Film.create!(title: "Eternal Sunshine of the Spotless Mind", year: 2004)
    film = Film.create!(title: "Eternal Sunshine of the Spotless Mind", year: 1999)
    assert_equal film, match("Eternal Sunshine of the Spotless Min (1999)").film
  end

  test "two films with the exact title and no year in the title still give none" do
    Film.create!(title: "Dune", year: 1984)
    Film.create!(title: "Dune", year: 2021)
    Film.create!(title: "Dune Part Two", year: 2024)
    assert_nil match("Dune").film
  end

  test "the better score wins" do
    best = Film.create!(title: "Eternal Sunshine of the Spotless Mind", year: 2004)
    Film.create!(title: "Eternal Sunshine of the Spotless Minds", year: 2005)
    assert_equal best, match("Eternal Sunshine of the Spotless Min").film
  end

  test "repeated words don't match a title without them, and match the film that has them" do
    Film.create!(title: "New York", year: 2009)
    assert_nil match("New York, New York").film
    film = Film.create!(title: "New York, New York", year: 1977)
    assert_equal film, match("New York, New York").film
  end

  test "Liar Liar doesn't match Liar" do
    Film.create!(title: "Liar", year: 1997)
    assert_nil match("Liar Liar").film
  end

  test "the same words in a different order don't match" do
    Film.create!(title: "Boy Meets Girl", year: 2014)
    assert_nil match("Girl Meets Boy").film
  end

  test "an odeon id finds its film whatever the title" do
    film = films(:vertigo)
    identify(film, "odeon", "HO1")
    result = match("Completely Different", film_data: film_data(identifiers: { "odeon" => "HO1" }))
    assert_equal film, result.film
    assert_equal 1.0, result.film_alias.confidence
    assert_equal film, result.film_alias.film
  end

  test "a moviexchange id finds its film" do
    film = films(:vertigo)
    identify(film, "moviexchange", "MX1")
    result = match("Completely Different", film_data: film_data(identifiers: { "moviexchange" => "MX1" }))
    assert_equal film, result.film
    assert_equal 1.0, result.film_alias.confidence
  end

  test "the odeon id wins over a moviexchange id held by another film" do
    odeon_film = films(:vertigo)
    other = films(:alien)
    identify(odeon_film, "odeon", "HO1")
    identify(other, "moviexchange", "MX1")
    result = match("Anything", film_data: film_data(identifiers: { "odeon" => "HO1", "moviexchange" => "MX1" }))
    assert_equal odeon_film, result.film
    assert_equal [ [ "odeon", "HO1" ] ], odeon_film.identifiers.pluck(:scheme, :value)
    assert_equal [ [ "moviexchange", "MX1" ] ], other.identifiers.pluck(:scheme, :value)
  end

  test "a title match adds the new ids to the film" do
    film = films(:vertigo)
    match("Vertigo", film_data: film_data(identifiers: { "odeon" => "HO1", "moviexchange" => "MX1" }))
    assert_equal [ [ "moviexchange", "MX1" ], [ "odeon", "HO1" ] ], film.identifiers.order(:scheme).pluck(:scheme, :value)
  end

  test "an alias hit adds the new ids to the film" do
    film = films(:vertigo)
    FilmAlias.create!(source_chain: @chain, raw_title: "Vertigo Special", film: film, confidence: 1.0)
    match("Vertigo Special", film_data: film_data(identifiers: { "odeon" => "HO1" }))
    assert_equal [ "HO1" ], film.identifiers.pluck(:value)
  end

  test "an id held by another film is not moved" do
    film = films(:vertigo)
    other = films(:alien)
    identify(film, "odeon", "HO1")
    identify(other, "moviexchange", "MX1")
    match("Vertigo", film_data: film_data(identifiers: { "odeon" => "HO1", "moviexchange" => "MX1" }))
    assert_equal [ "HO1" ], film.identifiers.pluck(:value)
    assert_equal [ "MX1" ], other.identifiers.pluck(:value)
  end

  test "without film data an unknown title still matches nothing" do
    assert_nil match("Unknown Film").film
  end

  test "with film data and no match a film is created" do
    data = film_data(title: "Dune: Part Three", release_date: Date.new(2026, 12, 18), runtime_minutes: 150, certificate: "12A",
                     synopsis: "S", identifiers: { "odeon" => "HO9", "moviexchange" => "MX9" })
    result = match("Dune: Part Three", film_data: data)
    film = result.film
    assert film.persisted?
    assert_equal [ "Dune: Part Three", nil, 150, "12A", "S", "dune part three" ],
                 film.slice(:title, :year, :runtime_minutes, :certificate, :synopsis, :normalized_title).values
    assert_equal [ [ "moviexchange", "MX9" ], [ "odeon", "HO9" ] ], film.identifiers.order(:scheme).pluck(:scheme, :value)
    assert_equal film, result.film_alias.film
    assert_equal 1.0, result.film_alias.confidence
  end

  test "a year in the film data title beats the release date" do
    film = match("Psycho", film_data: film_data(title: "Psycho (1960)", release_date: Date.new(2026, 1, 1), year: 2020)).film
    assert_equal 1960, film.year
  end

  test "the film data year beats the release date when the title has none" do
    assert_equal 2019, match("Joker", film_data: film_data(title: "Joker", year: 2019, release_date: Date.new(2026, 1, 1))).film.year
  end

  test "a release date alone never sets a created film's year" do
    film = match("Elf", film_data: film_data(title: "Elf", release_date: Date.new(2026, 11, 27))).film
    assert film.persisted?
    assert_nil film.year
  end

  test "film data without a title creates nothing" do
    assert_no_difference [ "Film.count", "FilmIdentifier.count" ] do
      [ nil, "", "  " ].each do |title|
        result = match("Unknown Film", film_data: film_data(title: title, identifiers: { "odeon" => "HO7" }))
        assert_nil result.film
        assert_nil result.film_alias.film
      end
    end
  end

  test "a create that collides leaves an unmatched alias" do
    Film.create!(title: "Crash", year: 1996)
    Film.create!(title: "Crash", year: 2004)
    result = nil
    assert_no_difference [ "Film.count", "FilmIdentifier.count" ] do
      result = match("Crash", film_data: film_data(title: "Crash", identifiers: { "odeon" => "HO5" }))
    end
    assert_nil result.film
    assert_nil result.film_alias.film
  end

  test "a create with a year out of range gives no film" do
    result = match("Old", film_data: film_data(title: "Old", year: 1500))
    assert_nil result.film
    assert_nil result.film_alias.film
  end

  test "a listing year stops a title match to a film of another year" do
    old = Film.create!(title: "Crash", year: 1996)
    film = match("Crash", film_data: film_data(title: "Crash", year: 2004, identifiers: { "odeon" => "HO2004" })).film
    assert_not_equal old, film
    assert_equal 2004, film.year
    assert_empty old.identifiers
    assert_equal [ "HO2004" ], film.identifiers.pluck(:value)
  end

  test "a listing year picks the film of that year" do
    Film.create!(title: "Crash", year: 1996)
    film = Film.create!(title: "Crash", year: 2004)
    assert_equal film, match("Crash", film_data: film_data(title: "Crash", year: 2004)).film
  end

  test "a release date alone does not restrict the title match" do
    film = films(:vertigo)
    assert_equal film, match("Vertigo", film_data: film_data(title: "Vertigo", release_date: Date.new(2026, 12, 1))).film
  end

  test "a suffixed listing title finds the film of its cleaned title and year" do
    film = Film.create!(title: "Avatar: Fire and Ash", year: 2026)
    identify(film, "odeon", "HO1")
    result = nil
    assert_no_difference -> { Film.count } do
      result = match("Avatar: Fire and Ash 3D", film_data: film_data(title: "Avatar: Fire and Ash", release_date: Date.new(2026, 12, 19), identifiers: { "odeon" => "HO2" }))
    end
    assert_equal film, result.film
    assert_equal [ "HO1", "HO2" ], film.identifiers.order(:value).pluck(:value)
    assert_equal 1.0, result.film_alias.confidence
  end

  test "a suffixed listing title with no year reuses the only film of its cleaned title" do
    film = Film.create!(title: "Avatar: Fire and Ash", year: nil)
    result = nil
    assert_no_difference -> { Film.count } do
      result = match("Avatar: Fire and Ash 3D", film_data: film_data(title: "Avatar: Fire and Ash", identifiers: { "odeon" => "HO4" }))
    end
    assert_equal film, result.film
    assert_equal [ "HO4" ], film.identifiers.pluck(:value)
  end

  test "a known-year collision finds the existing film" do
    film = Film.create!(title: "Crash", year: 2004)
    Film.create!(title: "Crash", year: 1996)
    result = match("Crash (Tamil)", film_data: film_data(title: "Crash", year: 2004, identifiers: { "odeon" => "HO3" }))
    assert_equal film, result.film
    assert_equal [ "HO3" ], film.identifiers.pluck(:value)
  end

  test "two films sharing a title and year are ambiguous" do
    Film.create!(title: films(:hamlet).title, year: films(:hamlet).year, tmdb_id: "999")
    assert_nil match("Hamlet (1996)").film
  end

  test "a listing with film data does not pick between two films of its title and year" do
    Film.create!(title: films(:hamlet).title, year: films(:hamlet).year, tmdb_id: "999")
    assert_no_difference "Film.count" do
      assert_nil match("Hamlet", film_data: film_data(title: "Hamlet", year: 1996)).film
    end
  end

  test "matches across chains by MovieXchange id" do
    film = Film.create!(title: "Dune Part Three", year: 2020)
    identify(film, "moviexchange", "a9ef")
    result = match("Dune Part Three", film_data: film_data(identifiers: { "vue" => "HO00015269", "moviexchange" => "a9ef" }))
    assert_equal film, result.film
    assert_equal [ [ "moviexchange", "a9ef" ], [ "vue", "HO00015269" ] ], film.identifiers.order(:scheme).pluck(:scheme, :value)
  end

  test "checks the listing's own scheme first" do
    vue_film = Film.create!(title: "Vue Film", year: 2020)
    mx_film = Film.create!(title: "MX Film", year: 2020)
    identify(vue_film, "vue", "HO1")
    identify(mx_film, "moviexchange", "MX1")
    result = match("Anything", film_data: film_data(identifiers: { "vue" => "HO1", "moviexchange" => "MX1" }))
    assert_equal vue_film, result.film
  end

  test "checks the ids in the listing's own order, not the schemes' order" do
    vue_film = Film.create!(title: "Vue Film", year: 2020)
    mx_film = Film.create!(title: "MX Film", year: 2020)
    identify(vue_film, "vue", "HO1")
    identify(mx_film, "moviexchange", "MX1")
    result = match("Anything", film_data: film_data(identifiers: { "moviexchange" => "MX1", "vue" => "HO1" }))
    assert_equal mx_film, result.film
  end
end
