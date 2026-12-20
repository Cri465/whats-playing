module Scrapers
  # A scraper never touches the database. It must raise on failure: an empty
  # list means "nothing is on", not "it broke".
  class Base
    attr_reader :chain

    def initialize(chain:)
      @chain = chain
    end

    # Takes a list because some chains have one endpoint for every venue.
    # from and to are London dates, both included.
    def fetch_showings(cinemas, from:, to:)
      raise NotImplementedError, "#{self.class} must implement #fetch_showings"
    end

    def listings_url(cinema)
      raise NotImplementedError, "#{self.class} must implement #listings_url"
    end
  end
end
