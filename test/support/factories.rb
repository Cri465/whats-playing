module Factories
  def create_chain(name: "Picturehouse", slug: nil, scraper_key: "fixture",
                   base_url: "https://example.test", **extra)
    slug ||= "chain-#{SecureRandom.hex(4)}"
    Chain.create!(name:, slug:, scraper_key:, base_url:, **extra)
  end

  def create_cinema(chain: nil, name: "The Ritzy", site_slug: "the-ritzy",
                    latitude: 51.4613, longitude: -0.1156, **extra)
    Cinema.create!(chain: chain || create_chain, name:, site_slug:,
                   latitude:, longitude:, **extra)
  end

  def create_user(email: nil, password: "password123", **extra)
    User.create!(email: email || "user#{SecureRandom.hex(4)}@example.test",
                 password:, **extra)
  end

  def create_film(title: "Vertigo", year: 1958, **extra)
    Film.create!(title:, year:, **extra)
  end
end
