Rails.application.config.to_prepare do
  Scrapers::Registry.register("fixture", Scrapers::Fixture)
end
