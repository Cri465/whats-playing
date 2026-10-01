module Scrapers
  # What a scraper returns: no ActiveRecord, no persistence, no knowledge of
  # how any of this is stored. Showings::Importer is the only thing that turns
  # these into rows.
  ShowingData = Data.define(:cinema_site_slug, :raw_title, :starts_at,
                            :screen_name, :formats, :booking_url, :external_id) do
    def initialize(cinema_site_slug:, raw_title:, starts_at:, screen_name: "",
                   formats: [], booking_url: nil, external_id: nil)
      super
    end
  end
end
