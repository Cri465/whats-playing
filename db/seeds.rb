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

# Every chain read through a gem; their cinemas come from `cinemas:sync`.
gem_chains = ChainGems.all.to_h do |chain_gem|
  chain = Chain.find_or_create_by!(slug: chain_gem.slug) do |new_chain|
    new_chain.assign_attributes(name: chain_gem.name, base_url: chain_gem.base_url, scraper_key: chain_gem.scraper_key)
  end
  [ chain_gem.slug, chain ]
end

# One cinema per chain near Hull, so seeding needs no network. `cinemas:sync`
# updates these by site_slug and owns every other cinema of these chains.
hull_cinemas = [
  [ "odeon", "440", "ODEON Hull", "Kingston Park, Kingston Street, Hull", 53.737, -0.3447,
    "https://www.odeon.co.uk/cinemas/hull/" ],
  [ "vue", "10065", "Vue Hull", "Princes Quay Shopping Centre, Princess Quay, Hull, HU1 2PQ", 53.74226, -0.33942,
    "https://www.myvue.com/cinema/hull-princes-quay" ],
  [ "cineworld", "40", "Cineworld Hull", "Gibraltar Road, Kingswood Retail Park, Hull, HU7 3DB", 53.79150, -0.35290,
    "http://www.cineworld.co.uk/cinemas/40/information" ],
  [ "everyman", "X06TJ", "Everyman York", "Blossom Street, York, YO24 1AJ", 53.9547, -1.0929,
    "https://www.everymancinema.com/theaters/x06tj-everyman-york" ],
  [ "showcase", "X06JK", "Showcase Leeds", "Gelderd Road, Batley, WF17 9TB", 53.7441, -1.6401,
    "https://www.showcasecinemas.co.uk/theaters/x06jk-showcase-cinema-de-lux-leeds" ]
].map do |slug, site_slug, name, address, latitude, longitude, listings_url|
  cinema = Cinema.find_or_create_by!(chain: gem_chains.fetch(slug), site_slug: site_slug) do |new_cinema|
    new_cinema.assign_attributes(name:, address:, latitude:, longitude:, listings_url:)
  end
  cinema.update!(listings_url: listings_url) if cinema.listings_url.nil?
  cinema
end
hull = hull_cinemas.first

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
  Current.set(skip_refresh: true) do
    Cinema.where(chain: [ picturehouse, curzon ]).find_each do |cinema|
      UserCinema.find_or_create_by!(user: user, cinema: cinema)
    end
  end

  hull_user = User.find_or_create_by!(email: "hull@example.test") do |new_user|
    new_user.password = "password123"
    new_user.home_latitude = hull.latitude
    new_user.home_longitude = hull.longitude
    new_user.search_radius_miles = 10
  end
  Current.set(skip_refresh: true) do
    hull_cinemas.each { |cinema| UserCinema.find_or_create_by!(user: hull_user, cinema: cinema) }
  end
end
