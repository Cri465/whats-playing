Rails.application.config.to_prepare do
  Scrapers::Registry.register("fixture", Scrapers::Fixture)
  ChainGems.all.each { |chain| Scrapers::Registry.register(chain.slug, Scrapers::CinebaseChain) }
end
