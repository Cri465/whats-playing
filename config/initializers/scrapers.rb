Rails.application.config.to_prepare do
  Scrapers::Registry.register("fixture", Scrapers::Fixture)
  Scrapers::Registry.register("odeon", Scrapers::CinebaseChain)
end
