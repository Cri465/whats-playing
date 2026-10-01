module Scrapers
  module Registry
    class UnknownScraper < StandardError; end

    @scrapers = {}

    class << self
      def register(key, klass)
        @scrapers[key.to_s] = klass
      end

      def lookup(key)
        @scrapers.fetch(key.to_s) do
          raise UnknownScraper,
                "no scraper registered for #{key.inspect} (known: #{keys.join(', ')})"
        end
      end

      def for(chain)
        lookup(chain.scraper_key).new(chain: chain)
      end

      def keys
        @scrapers.keys
      end
    end
  end
end
