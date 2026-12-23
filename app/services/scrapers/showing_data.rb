module Scrapers
  # One showing as a cinema's site lists it, before any matching to films.
  class ShowingData < Data.define(:cinema_site_slug, :raw_title, :starts_at, :screen_name, :formats, :booking_url, :external_id, :film_starts_at, :film, :premium_screen)
    def initialize(cinema_site_slug:, raw_title:, starts_at:, screen_name: "", formats: [], booking_url: nil, external_id: nil, film_starts_at: nil, film: nil, premium_screen: false)
      super
    end
  end
end
