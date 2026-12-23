# Safe to run repeatedly: every record is found by its natural key first.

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

# A few places to search for until `places:import` brings in the rest and takes
# these over by GeoNames id.
[
  [ 2643743, "London", [], "Greater London", "England", 8_961_989, 51.50853, -0.12574 ],
  [ 2644688, "Leeds", [], "City and Borough of Leeds", "England", 536_280, 53.79648, -1.54785 ],
  [ 2655984, "Belfast", [], "City of Belfast", "Northern Ireland", 348_005, 54.59682, -5.92541 ],
  [ 2645425, "Kingston upon Hull", [ "Hull" ], "City of Kingston upon Hull", "England", 314_018, 53.7446, -0.33525 ],
  [ 2633352, "York", [], "City of York", "England", 156_135, 53.95763, -1.08271 ],
  [ 2656168, "Batley", [], "Kirklees", "England", 39_013, 53.70291, -1.6337 ],
  [ 2644689, "Leeds", [], "Kent", "England", 0, 51.24677, 0.60682 ]
].each do |geonames_id, name, names, area, nation, population, latitude, longitude|
  Place.find_or_create_by!(geonames_id: geonames_id) do |place|
    place.assign_attributes(name:, names:, area:, nation:, population:, latitude:, longitude:)
  end
end

# A demo login with a published password must never exist in production: the
# Docker entrypoint seeds new databases there.
unless Rails.env.production?
  user = User.find_or_create_by!(email: "you@example.test") do |new_user|
    new_user.password = "password123"
  end
  user.update!(admin: true) unless user.admin?

  # Following is what makes a cinema due for a scrape.
  hull_cinemas.each { |cinema| user.follow(cinema) }
end
