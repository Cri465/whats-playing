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

odeon_gem = ChainGems.fetch("odeon")
odeon = Chain.find_or_create_by!(slug: odeon_gem.slug) do |chain|
  chain.assign_attributes(name: odeon_gem.name, base_url: odeon_gem.base_url, scraper_key: odeon_gem.scraper_key)
end

# `odeon:sync_cinemas` owns every other ODEON cinema and refines this one.
hull = Cinema.find_or_create_by!(chain: odeon, site_slug: "440") do |new_cinema|
  new_cinema.name = "ODEON Hull"
  new_cinema.address = "Kingston Park, Kingston Street, Hull"
  new_cinema.latitude = 53.737
  new_cinema.longitude = -0.3447
  new_cinema.listings_url = "https://www.odeon.co.uk/cinemas/hull/"
end
hull.update!(listings_url: "https://www.odeon.co.uk/cinemas/hull/") if hull.listings_url.nil?

# Listings that carry film data (ODEON's) create their own films when nothing
# matches; one without it (a title only) for a film not seeded here stays an
# unmatched alias.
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
  user.update!(admin: true) unless user.admin?

  # Following is what makes a cinema due for a scrape.
  Cinema.where(chain: [ picturehouse, curzon ]).find_each do |cinema|
    UserCinema.find_or_create_by!(user: user, cinema: cinema)
  end

  hull_user = User.find_or_create_by!(email: "hull@example.test") do |new_user|
    new_user.password = "password123"
    new_user.home_latitude = hull.latitude
    new_user.home_longitude = hull.longitude
    new_user.search_radius_miles = 10
  end
  UserCinema.find_or_create_by!(user: hull_user, cinema: hull)
end
