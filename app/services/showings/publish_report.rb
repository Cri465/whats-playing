# When a chain's new showings appear: counts of showings first seen in each
# London weekday and 3-hour slot, so the owner can choose refresh times. Each
# cinema's first import is left out, as it brings in everything at once.
module Showings
  class PublishReport
    SLOTS = 8

    # Rows of [weekday (Date#wday), slot (0..7, hour / 3), new_showings, fetched].
    def self.call(chain:, since: 28.days.ago) = new(chain, since).call

    def initialize(chain, since)
      @chain = chain
      @since = since
    end

    def call
      (0..6).flat_map do |weekday|
        (0...SLOTS).map { |slot| [ weekday, slot, created.fetch([ weekday, slot ], 0), fetched.include?([ weekday, slot ]) ] }
      end
    end

    private

    def created
      @created ||= Showing.joins(:cinema).where(cinemas: { chain_id: @chain.id }).where(created_at: @since..)
                          .where("cinemas.first_scraped_at IS NULL OR showings.created_at > cinemas.first_scraped_at")
                          .group(CREATED_BUCKET).count
    end

    def fetched
      @fetched ||= ScrapeRun.where(chain: @chain, status: "succeeded", started_at: @since..)
                            .group(STARTED_BUCKET).count.keys.to_set
    end

    # [weekday, slot] of a UTC timestamp column, in London time.
    CREATED_BUCKET = [
      Arel.sql("EXTRACT(DOW FROM (showings.created_at AT TIME ZONE 'UTC') AT TIME ZONE 'Europe/London')::int"),
      Arel.sql("(EXTRACT(HOUR FROM (showings.created_at AT TIME ZONE 'UTC') AT TIME ZONE 'Europe/London')::int / 3)")
    ].freeze
    STARTED_BUCKET = [
      Arel.sql("EXTRACT(DOW FROM (scrape_runs.started_at AT TIME ZONE 'UTC') AT TIME ZONE 'Europe/London')::int"),
      Arel.sql("(EXTRACT(HOUR FROM (scrape_runs.started_at AT TIME ZONE 'UTC') AT TIME ZONE 'Europe/London')::int / 3)")
    ].freeze
  end
end
