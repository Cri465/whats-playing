require "test_helper"

class Films::MatcherTest < ActiveSupport::TestCase
  include EmptyDatabase
  setup { @chain = create_chain }

  def match(raw_title, film_data: nil) = Films::Matcher.call(raw_title: raw_title, chain: @chain, film_data: film_data)

  def film_data(**attrs) = Scrapers::FilmData.new(**attrs)

  def identify(film, scheme, value) = film.identifiers.create!(scheme: scheme, value: value)

  test "matches a title and year" do
    film = create_film(title: "Dune", year: 2021)
    create_film(title: "Dune", year: 1984)
    assert_equal film, match("Dune (2021)").film
  end

  test "matches the title alone when one film has it" do
    film = create_film(title: "Vertigo", year: 1958)
    assert_equal film, match("VERTIGO").film
  end

  test "returns the normalized title" do
    result = match("Vertigo (1958) 4K")
    assert_equal "vertigo", result.normalized.title
    assert_equal 1958, result.normalized.year
    assert_equal [ "4K" ], result.normalized.tokens
  end

  test "two films with the title and no year in the title give none" do
    create_film(title: "Dune", year: 1984)
    create_film(title: "Dune", year: 2021)
    assert_nil match("Dune").film
  end

  test "a film of unknown year and one of known year with the title give none" do
    create_film(title: "Dune", year: nil)
    create_film(title: "Dune", year: 2021)
    assert_nil match("Dune").film
  end

  test "a title with a year doesn't match a film of a different year" do
    create_film(title: "Dune", year: 2021)
    assert_nil match("Dune (1984)").film
  end

  test "a title with a year matches a film of unknown year" do
    film = create_film(title: "Dune", year: nil)
    assert_equal film, match("Dune (1984)").film
  end

  test "a title with a year prefers the film of that year over one of unknown year" do
    create_film(title: "Dune", year: nil)
    film = create_film(title: "Dune", year: 1984)
    assert_equal film, match("Dune (1984)").film
  end

  test "a blank title gives none" do
    create_film(title: "Vertigo")
    [ nil, "", "  ", "(1958)" ].each { |raw| assert_nil match(raw).film, raw.inspect }
  end

  test "a match records an alias with confidence 1.0" do
    film = create_film(title: "Vertigo")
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
    film = create_film(title: "Unknown", year: 2000)
    assert_no_difference "FilmAlias.count" do
      assert_equal film, match("Unknown").film
    end
    assert_equal [ film, 1.0 ], FilmAlias.sole.values_at(:film, :confidence)
  end

  test "an existing matched alias is used even when the film's title has changed" do
    film = create_film(title: "Vertigo")
    match("Vertigo")
    film.update!(title: "Rear Window")
    result = match("Vertigo")
    assert_equal film, result.film
    assert_equal FilmAlias.sole, result.film_alias
  end

  test "an alias whose film was deleted is retried" do
    film = create_film(title: "Vertigo")
    match("Vertigo")
    film.destroy!
    replacement = create_film(title: "Vertigo", year: 1958)
    assert_equal replacement, match("Vertigo").film
    assert_equal 1, FilmAlias.count
  end

  test "another chain's alias isn't used" do
    film = create_film(title: "Vertigo")
    FilmAlias.create!(raw_title: "Showing Title", source_chain: create_chain, film: film)
    assert_nil match("Showing Title").film
    assert_equal 2, FilmAlias.count
  end

  test "a blank title records nothing" do
    assert_no_difference "FilmAlias.count" do
      [ nil, "", "  ", "(1958)" ].each { |raw| match(raw) }
    end
  end

  test "a close misspelling matches, saving the score as the alias's confidence" do
    film = create_film(title: "Eternal Sunshine of the Spotless Mind", year: 2004)
    result = match("Eternal Sunshine of the Spotless Min")
    assert_equal film, result.film
    assert_equal result.film_alias, FilmAlias.sole
    assert_operator result.film_alias.confidence, :>=, 0.85
    assert_operator result.film_alias.confidence, :<, 1
  end

  test "a similar title found once is remembered" do
    film = create_film(title: "Eternal Sunshine of the Spotless Mind", year: 2004)
    match("Eternal Sunshine of the Spotless Min")
    film.update!(title: "Something Else")
    assert_equal film, match("Eternal Sunshine of the Spotless Min").film
  end

  test "Aliens doesn't match Alien" do
    create_film(title: "Alien", year: 1979)
    assert_nil match("Aliens").film
  end

  test "Rocky II doesn't match Rocky III" do
    create_film(title: "Rocky III", year: 1982)
    assert_nil match("Rocky II").film
  end

  test "numbers are compared by value across digits, Roman numerals and words" do
    film = create_film(title: "Lord of the Rings the Return of the King Part 2", year: nil)
    assert_equal film, match("Lord of the Rings the Return of the King Part II").film
    assert_equal film, match("Lord of the Rings the Return of the King Part Two").film
    assert_nil match("Lord of the Rings the Return of the King Part III").film
    assert_nil match("Lord of the Rings the Return of the King Part 3").film
  end

  test "a misspelling with a year doesn't match a film of another year" do
    create_film(title: "Eternal Sunshine of the Spotless Mind", year: 2004)
    assert_nil match("Eternal Sunshine of the Spotless Min (1999)").film
  end

  test "a misspelling matches nothing when two films share the real title" do
    create_film(title: "Eternal Sunshine of the Spotless Mind", year: 2004)
    create_film(title: "Eternal Sunshine of the Spotless Mind", year: 1999)
    assert_nil match("Eternal Sunshine of the Spotless Min").film
  end

  test "a misspelling with a year picks the film of that year" do
    create_film(title: "Eternal Sunshine of the Spotless Mind", year: 2004)
    film = create_film(title: "Eternal Sunshine of the Spotless Mind", year: 1999)
    assert_equal film, match("Eternal Sunshine of the Spotless Min (1999)").film
  end

  test "two films with the exact title and no year in the title still give none" do
    create_film(title: "Dune", year: 1984)
    create_film(title: "Dune", year: 2021)
    create_film(title: "Dune Part Two", year: 2024)
    assert_nil match("Dune").film
  end

  test "the better score wins" do
    best = create_film(title: "Eternal Sunshine of the Spotless Mind", year: 2004)
    create_film(title: "Eternal Sunshine of the Spotless Minds", year: 2005)
    assert_equal best, match("Eternal Sunshine of the Spotless Min").film
  end

  test "repeated words don't match a title without them, and match the film that has them" do
    create_film(title: "New York", year: 2009)
    assert_nil match("New York, New York").film
    film = create_film(title: "New York, New York", year: 1977)
    assert_equal film, match("New York, New York").film
  end

  test "Liar Liar doesn't match Liar" do
    create_film(title: "Liar", year: 1997)
    assert_nil match("Liar Liar").film
  end

  test "the same words in a different order don't match" do
    create_film(title: "Boy Meets Girl", year: 2014)
    assert_nil match("Girl Meets Boy").film
  end

  test "an odeon id finds its film whatever the title" do
    film = create_film(title: "Vertigo", year: 1958)
    identify(film, "odeon", "HO1")
    result = match("Completely Different", film_data: film_data(identifiers: { "odeon" => "HO1" }))
    assert_equal film, result.film
    assert_equal 1.0, result.film_alias.confidence
    assert_equal film, result.film_alias.film
  end

  test "a moviexchange id finds its film" do
    film = create_film(title: "Vertigo", year: 1958)
    identify(film, "moviexchange", "MX1")
    result = match("Completely Different", film_data: film_data(identifiers: { "moviexchange" => "MX1" }))
    assert_equal film, result.film
    assert_equal 1.0, result.film_alias.confidence
  end

  test "the odeon id wins over a moviexchange id held by another film" do
    odeon_film = create_film(title: "Vertigo", year: 1958)
    other = create_film(title: "Psycho", year: 1960)
    identify(odeon_film, "odeon", "HO1")
    identify(other, "moviexchange", "MX1")
    result = match("Anything", film_data: film_data(identifiers: { "odeon" => "HO1", "moviexchange" => "MX1" }))
    assert_equal odeon_film, result.film
    assert_equal [ [ "odeon", "HO1" ] ], odeon_film.identifiers.pluck(:scheme, :value)
    assert_equal [ [ "moviexchange", "MX1" ] ], other.identifiers.pluck(:scheme, :value)
  end

  test "a title match adds the new ids to the film" do
    film = create_film(title: "Vertigo", year: 1958)
    match("Vertigo", film_data: film_data(identifiers: { "odeon" => "HO1", "moviexchange" => "MX1" }))
    assert_equal [ [ "moviexchange", "MX1" ], [ "odeon", "HO1" ] ], film.identifiers.order(:scheme).pluck(:scheme, :value)
  end

  test "an alias hit adds the new ids to the film" do
    film = create_film(title: "Vertigo", year: 1958)
    FilmAlias.create!(source_chain: @chain, raw_title: "Vertigo Special", film: film, confidence: 1.0)
    match("Vertigo Special", film_data: film_data(identifiers: { "odeon" => "HO1" }))
    assert_equal [ "HO1" ], film.identifiers.pluck(:value)
  end

  test "an id held by another film is not moved" do
    film = create_film(title: "Vertigo", year: 1958)
    other = create_film(title: "Psycho", year: 1960)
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
    film = match("Vertigo", film_data: film_data(title: "Vertigo (1958)", release_date: Date.new(2026, 1, 1), year: 2020)).film
    assert_equal 1958, film.year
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
    [ nil, "", "  " ].each do |title|
      result = match("Unknown Film", film_data: film_data(title: title, identifiers: { "odeon" => "HO7" }))
      assert_nil result.film
      assert_nil result.film_alias.film
    end
    assert_equal 0, Film.count
    assert_equal 0, FilmIdentifier.count
  end

  test "a create that collides leaves an unmatched alias" do
    create_film(title: "Crash", year: 1996)
    create_film(title: "Crash", year: 2004)
    result = nil
    assert_no_difference -> { Film.count } do
      result = match("Crash", film_data: film_data(title: "Crash", identifiers: { "odeon" => "HO5" }))
    end
    assert_nil result.film
    assert_nil result.film_alias.film
    assert_equal 0, FilmIdentifier.count
  end

  test "a create with a year out of range gives no film" do
    result = match("Old", film_data: film_data(title: "Old", year: 1500))
    assert_nil result.film
    assert_nil result.film_alias.film
  end

  test "a listing year stops a title match to a film of another year" do
    old = create_film(title: "Crash", year: 1996)
    film = match("Crash", film_data: film_data(title: "Crash", year: 2004, identifiers: { "odeon" => "HO2004" })).film
    assert_not_equal old, film
    assert_equal 2004, film.year
    assert_empty old.identifiers
    assert_equal [ "HO2004" ], film.identifiers.pluck(:value)
  end

  test "a listing year picks the film of that year" do
    create_film(title: "Crash", year: 1996)
    film = create_film(title: "Crash", year: 2004)
    assert_equal film, match("Crash", film_data: film_data(title: "Crash", year: 2004)).film
  end

  test "a release date alone does not restrict the title match" do
    film = create_film(title: "Vertigo", year: 1958)
    assert_equal film, match("Vertigo", film_data: film_data(title: "Vertigo", release_date: Date.new(2026, 12, 1))).film
  end

  test "a suffixed listing title finds the film of its cleaned title and year" do
    film = create_film(title: "Avatar: Fire and Ash", year: 2026)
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
    film = create_film(title: "Avatar: Fire and Ash", year: nil)
    result = nil
    assert_no_difference -> { Film.count } do
      result = match("Avatar: Fire and Ash 3D", film_data: film_data(title: "Avatar: Fire and Ash", identifiers: { "odeon" => "HO4" }))
    end
    assert_equal film, result.film
    assert_equal [ "HO4" ], film.identifiers.pluck(:value)
  end

  test "a known-year collision finds the existing film" do
    film = create_film(title: "Crash", year: 2004)
    create_film(title: "Crash", year: 1996)
    result = match("Crash (Tamil)", film_data: film_data(title: "Crash", year: 2004, identifiers: { "odeon" => "HO3" }))
    assert_equal film, result.film
    assert_equal [ "HO3" ], film.identifiers.pluck(:value)
  end

  test "two films sharing a title and year are ambiguous" do
    create_film(title: "Hamlet", year: 1996, tmdb_id: "10549")
    create_film(title: "Hamlet", year: 1996, tmdb_id: "999")
    assert_nil match("Hamlet (1996)").film
  end

  test "a listing with film data does not pick between two films of its title and year" do
    create_film(title: "Hamlet", year: 1996, tmdb_id: "10549")
    create_film(title: "Hamlet", year: 1996, tmdb_id: "999")
    assert_no_difference "Film.count" do
      assert_nil match("Hamlet", film_data: film_data(title: "Hamlet", year: 1996)).film
    end
  end

  test "matches across chains by MovieXchange id" do
    film = create_film(title: "Dune Part Three")
    identify(film, "moviexchange", "a9ef")
    result = match("Dune Part Three", film_data: film_data(identifiers: { "vue" => "HO00015269", "moviexchange" => "a9ef" }))
    assert_equal film, result.film
    assert_equal [ [ "moviexchange", "a9ef" ], [ "vue", "HO00015269" ] ], film.identifiers.order(:scheme).pluck(:scheme, :value)
  end

  test "checks the listing's own scheme first" do
    vue_film = create_film(title: "Vue Film")
    mx_film = create_film(title: "MX Film")
    identify(vue_film, "vue", "HO1")
    identify(mx_film, "moviexchange", "MX1")
    result = match("Anything", film_data: film_data(identifiers: { "vue" => "HO1", "moviexchange" => "MX1" }))
    assert_equal vue_film, result.film
  end

  test "checks the ids in the listing's own order, not the schemes' order" do
    vue_film = create_film(title: "Vue Film")
    mx_film = create_film(title: "MX Film")
    identify(vue_film, "vue", "HO1")
    identify(mx_film, "moviexchange", "MX1")
    result = match("Anything", film_data: film_data(identifiers: { "moviexchange" => "MX1", "vue" => "HO1" }))
    assert_equal mx_film, result.film
  end
end
