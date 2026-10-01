module Scrapers
  # Reads committed listings from disk instead of the network. Phase 1 ships no
  # real scrapers, so this is what proves the importer, matcher and resolver
  # handle realistic data end to end.
  #
  # Fixture dates are relative offsets ("starts_in_days") so committed files
  # never go stale and the acceptance path works on any date.
  class Fixture < Base
    class << self
      attr_writer :fixture_root

      def fixture_root
        @fixture_root ||= Rails.root.join("db/scrape_fixtures")
      end
    end

    def fetch_showings(cinemas)
      return [] unless fixture_path.exist?

      wanted = cinemas.map(&:site_slug).compact.to_set

      payload.fetch("showings", [])
             .select { |row| wanted.include?(row["cinema_site_slug"]) }
             .map { |row| build(row) }
    end

    def listings_url(cinema)
      "#{chain.base_url}/cinema/#{cinema.site_slug}/whats-on"
    end

    private

    def fixture_path
      self.class.fixture_root.join("#{chain.slug}.json")
    end

    def payload
      @payload ||= JSON.parse(fixture_path.read)
    end

    def build(row)
      ShowingData.new(
        cinema_site_slug: row.fetch("cinema_site_slug"),
        raw_title: row.fetch("raw_title"),
        starts_at: starts_at_for(row),
        screen_name: row["screen_name"].to_s,
        formats: Array(row["formats"]),
        booking_url: row["booking_url"],
        external_id: row["external_id"]
      )
    end

    def starts_at_for(row)
      return Time.zone.parse(row["starts_at"]) if row["starts_at"].present?

      date = Date.current + row.fetch("starts_in_days", 0).to_i
      hour, minute = row.fetch("time", "19:30").split(":").map(&:to_i)
      Time.zone.local(date.year, date.month, date.day, hour, minute)
    end
  end

  Registry.register("fixture", Fixture)
end
