# Idempotent: safe to re-run, and the acceptance test loads this file directly.

picturehouse = Chain.find_or_create_by!(slug: "picturehouse") do |chain|
  chain.name = "Picturehouse"
  chain.scraper_key = "fixture"
  chain.base_url = "https://www.picturehouses.com"
end

curzon = Chain.find_or_create_by!(slug: "curzon") do |chain|
  chain.name = "Curzon"
  chain.scraper_key = "fixture"
  chain.base_url = "https://www.curzon.com"
end

VENUES = [
  [ picturehouse, "The Ritzy",               "the-ritzy",               "SW2 1JG", 51.4613, -0.1156 ],
  [ picturehouse, "Clapham Picturehouse",    "clapham-picturehouse",    "SW4 7UG", 51.4626, -0.1382 ],
  [ picturehouse, "Hackney Picturehouse",    "hackney-picturehouse",    "E8 1HE",  51.5470, -0.0552 ],
  [ picturehouse, "Crouch End Picturehouse", "crouch-end-picturehouse", "N8 8DU",  51.5790, -0.1230 ],
  [ curzon,       "Curzon Soho",             "soho",                    "W1D 5DY", 51.5129, -0.1316 ],
  [ curzon,       "Curzon Bloomsbury",       "bloomsbury",              "WC1N 1AW", 51.5219, -0.1270 ],
  [ curzon,       "Curzon Mayfair",          "mayfair",                 "W1J 7TY", 51.5071, -0.1458 ],
  [ curzon,       "Curzon Aldgate",          "aldgate",                 "E1 8AL",  51.5143, -0.0755 ]
].freeze

VENUES.each do |chain, name, slug, postcode, latitude, longitude|
  Cinema.find_or_create_by!(chain: chain, site_slug: slug) do |cinema|
    cinema.name = name
    cinema.postcode = postcode
    cinema.latitude = latitude
    cinema.longitude = longitude
  end
end

# Films arrive from seeds in phase 1 and from TMDB in phase 2. The matcher
# never invents them, so anything the fixtures list that is absent here
# becomes an unmatched FilmAlias — which is the backlog, working as intended.
FILMS = [
  [ "Vertigo", 1958, 128, "PG" ],
  [ "The Thing", 1982, 109, "18" ],
  [ "2001: A Space Odyssey", 1968, 149, "U" ],
  [ "Stalker", 1979, 162, "PG" ],
  [ "Dune: Part Two", 2024, 166, "12A" ],
  [ "Anora", 2024, 139, "18" ]
].freeze

FILMS.each do |title, year, runtime, certificate|
  Film.find_or_create_by!(title: title, year: year) do |film|
    film.runtime_minutes = runtime
    film.certificate = certificate
  end
end

user = User.find_or_initialize_by(email: "you@example.test")
if user.new_record?
  user.password = "password123"
  user.home_postcode = "SW2 1JG"
  user.home_latitude = 51.4613
  user.home_longitude = -0.1156
  user.search_radius_miles = 10
  user.save!
end

# Following a cinema is what makes it scrapable, so the seeded account follows
# all of them.
Cinema.find_each do |cinema|
  UserCinema.find_or_create_by!(user: user, cinema: cinema)
end

puts "Seeded #{Chain.count} chains, #{Cinema.count} cinemas, #{Film.count} films."
