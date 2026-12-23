module Scrapers
  # Reads <root>/<chain-slug>.json instead of the web. Each file is
  # { "showings": [ ... ] }; a row is dated by "starts_in_days" from today and
  # "time", so the files never go stale, or by an absolute "starts_at". A missing
  # or malformed file raises.
  class Fixture < Base
    def initialize(chain:, root: Rails.root.join("test/fixtures/scrapes"))
      super(chain: chain)
      @root = Pathname(root)
    end

    def fetch_showings(cinemas, from:, to:)
      wanted = cinemas.map(&:site_slug)
      rows = JSON.parse(@root.join("#{chain.slug}.json").read).fetch("showings")
      data = rows.select { |row| wanted.include?(row["cinema_site_slug"]) }.map { |row| showing_data(row) }
      data.select { |row| (from..to).cover?(row.starts_at.in_time_zone.to_date) }
    end

    def listings_url(cinema)
      "#{chain.base_url}/cinema/#{cinema.site_slug}/whats-on"
    end

    private

    def showing_data(row)
      ShowingData.new(
        cinema_site_slug: row["cinema_site_slug"],
        raw_title: row["raw_title"],
        starts_at: starts_at(row),
        screen_name: row.fetch("screen_name", ""),
        formats: row.fetch("formats", []),
        booking_url: row["booking_url"],
        external_id: row["external_id"]
      )
    end

    def starts_at(row)
      return Time.zone.parse(row["starts_at"]) if row["starts_at"]

      Time.zone.parse("#{Time.zone.today + row.fetch('starts_in_days')} #{row.fetch('time')}")
    end
  end
end

Scrapers::Registry.register("fixture", Scrapers::Fixture)
