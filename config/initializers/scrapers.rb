Rails.application.config.to_prepare do
  ChainGems.all.each { |chain| Scrapers::Registry.register(chain.slug, Scrapers::CinebaseChain) }
end
