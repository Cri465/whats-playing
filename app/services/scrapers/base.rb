module Scrapers
  # A scraper is a function from a chain's published listings to ShowingData.
  # It never touches the database.
  #
  # fetch_showings takes a collection because chains differ: some publish a
  # page per venue, others one endpoint covering every venue. Per-venue
  # scrapers loop internally; bulk scrapers make a single call.
  class Base
    attr_reader :chain

    def initialize(chain:)
      @chain = chain
    end

    def fetch_showings(cinemas)
      raise NotImplementedError, "#{self.class} must implement #fetch_showings"
    end

    # URL construction belongs to the scraper, not to the data. A chain
    # redesigning its URLs is a one-method change here rather than a migration
    # across every Cinema row.
    def listings_url(cinema)
      raise NotImplementedError, "#{self.class} must implement #listings_url"
    end
  end
end
