module Scrapers
  # What a cinema's site says about a film, for matching it or creating it.
  # Identifiers map a scheme ("odeon", "moviexchange") to the film's id in it.
  class FilmData < Data.define(:title, :year, :release_date, :runtime_minutes, :certificate, :synopsis, :poster_url, :identifiers)
    def initialize(title: nil, year: nil, release_date: nil, runtime_minutes: nil, certificate: nil, synopsis: nil, poster_url: nil, identifiers: {})
      super
    end
  end
end
