module Scrapers
  # Maps Chain#scraper_key to a scraper class.
  module Registry
    @scrapers = {}

    class << self
      attr_reader :scrapers

      def register(key, klass)
        @scrapers[key.to_s] = klass
      end

      def for(chain)
        klass = @scrapers.fetch(chain.scraper_key) do
          raise UnknownScraper, "No scraper registered for #{chain.scraper_key.inspect}. Known keys: #{@scrapers.keys.sort.join(', ')}"
        end
        klass.new(chain: chain)
      end
    end
  end
end
