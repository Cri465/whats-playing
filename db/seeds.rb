# Safe to run repeatedly: every record is found by its natural key first.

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

[
  [ picturehouse, "The Ritzy",               "the-ritzy",               "SW2 1JG",  51.4613, -0.1156 ],
  [ picturehouse, "Clapham Picturehouse",    "clapham-picturehouse",    "SW4 7UG",  51.4626, -0.1382 ],
  [ picturehouse, "Hackney Picturehouse",    "hackney-picturehouse",    "E8 1HE",   51.5470, -0.0552 ],
  [ picturehouse, "Crouch End Picturehouse", "crouch-end-picturehouse", "N8 8DU",   51.5790, -0.1230 ],
  [ curzon,       "Curzon Soho",             "soho",                    "W1D 5DY",  51.5129, -0.1316 ],
  [ curzon,       "Curzon Bloomsbury",       "bloomsbury",              "WC1N 1AW", 51.5219, -0.1270 ],
  [ curzon,       "Curzon Mayfair",          "mayfair",                 "W1J 7TY",  51.5071, -0.1458 ],
  [ curzon,       "Curzon Aldgate",          "aldgate",                 "E1 8AL",   51.5143, -0.0755 ]
].each do |chain, name, site_slug, postcode, latitude, longitude|
  cinema = Cinema.find_or_create_by!(chain: chain, site_slug: site_slug) do |new_cinema|
    new_cinema.name = name
    new_cinema.postcode = postcode
    new_cinema.latitude = latitude
    new_cinema.longitude = longitude
  end
  listings_url = Scrapers::Registry.for(chain).listings_url(cinema)
  cinema.update!(listings_url: listings_url) unless cinema.listings_url == listings_url
end

# The matcher never invents films, so a listing for a film not seeded here
# stays an unmatched alias.
[
  [ "Vertigo",               1958, 128, "PG" ],
  [ "The Thing",             1982, 109, "18" ],
  [ "2001: A Space Odyssey", 1968, 149, "U" ],
  [ "Stalker",               1979, 162, "PG" ],
  [ "Dune: Part Two",        2024, 166, "12A" ],
  [ "Anora",                 2024, 139, "18" ]
].each do |title, year, runtime_minutes, certificate|
  Film.find_or_create_by!(title: title, year: year) do |film|
    film.runtime_minutes = runtime_minutes
    film.certificate = certificate
  end
end

# A demo login with a published password must never exist in production: the
# Docker entrypoint seeds new databases there.
unless Rails.env.production?
  ritzy = Cinema.find_by!(site_slug: "the-ritzy")
  user = User.find_or_create_by!(email: "you@example.test") do |new_user|
    new_user.password = "password123"
    new_user.home_postcode = ritzy.postcode
    new_user.home_latitude = ritzy.latitude
    new_user.home_longitude = ritzy.longitude
    new_user.search_radius_miles = 10
  end

  # Following is what makes a cinema due for a scrape.
  Cinema.find_each { |cinema| UserCinema.find_or_create_by!(user: user, cinema: cinema) }
end
