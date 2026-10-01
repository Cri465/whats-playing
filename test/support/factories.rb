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

  def create_release(film: nil, kind: "wide", starts_on: Date.new(2026, 10, 3), ends_on: nil, **extra)
    Release.create!(film: film || create_film, kind:, starts_on:,
                    ends_on: ends_on || starts_on, **extra)
  end

  def create_scrape_run(chain: nil, status: "running", **extra)
    ScrapeRun.create!(chain: chain || create_chain, status:,
                      started_at: extra.delete(:started_at) || Time.current, **extra)
  end

  def create_showing(release: nil, cinema: nil, starts_at: Time.utc(2026, 10, 3, 19, 30), **extra)
    Showing.create!(release: release || @release || create_release,
                    cinema: cinema || @cinema || create_cinema,
                    starts_at:, **extra)
  end

  def create_user_cinema(user: nil, cinema: nil, **extra)
    UserCinema.create!(user: user || create_user, cinema: cinema || create_cinema, **extra)
  end

  def create_user_film(user: nil, film: nil, **extra)
    UserFilm.create!(user: user || create_user, film: film || create_film, **extra)
  end
end
