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
