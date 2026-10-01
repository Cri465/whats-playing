Rails.application.config.to_prepare do
  # Registration lives at the bottom of each scraper file, so each must be
  # loaded for the registry to know about it. One line per scraper; phase 2
  # adds the real ones here.
  Scrapers::Fixture
end
