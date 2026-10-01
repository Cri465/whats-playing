module Showings
  # The only writer of Showing rows.
  #
  # Owns the upsert, the ScrapeRun bookkeeping, withdrawal of listings that
  # have disappeared, and the calls into film matching and release derivation.
  # Scrapers hand it value objects and know nothing about any of this.
  class Importer
    def self.call(chain:, scraper: nil)
      new(chain: chain, scraper: scraper).call
    end

    def initialize(chain:, scraper: nil)
      @chain = chain
      @scraper = scraper
      @created = 0
      @updated = 0
      @skipped = 0
      @seen_cinema_ids = []
    end

    def call
      # Created outside the transaction so a rollback still leaves a record of
      # what was attempted and why it failed.
      run = ScrapeRun.create!(chain: chain, status: "running", started_at: Time.current)

      begin
        @scraper ||= Scrapers::Registry.for(chain)

        ActiveRecord::Base.transaction do
          import_rows(run)
          withdraw_unseen(run)
          touch_cinemas
        end

        run.update!(status: "succeeded", finished_at: Time.current,
                    showings_created: created, showings_updated: updated,
                    showings_skipped: skipped)
      rescue StandardError => e
        backtrace_line = e.backtrace&.first
        message = "#{e.class}: #{e.message}"
        message += " (#{backtrace_line})" if backtrace_line
        run.update!(status: "failed", finished_at: Time.current, error_message: message)
      end

      run
    end

    private

    attr_reader :chain, :scraper, :created, :updated, :skipped, :seen_cinema_ids

    def cinemas
      @cinemas ||= chain.cinemas.active.to_a
    end

    def cinemas_by_slug
      @cinemas_by_slug ||= cinemas.index_by(&:site_slug)
    end

    def import_rows(run)
      rows = scraper.fetch_showings(cinemas)

      # If scraper succeeded but returned no rows, it scraped all cinemas and found nothing.
      # Scrapers must raise on failure and never return [] silently; a scraper that swallowed
      # an error and returned [] would withdraw the whole chain.
      @seen_cinema_ids = cinemas.map(&:id) if rows.empty?

      rows.each { |data| import_row(data, run) }
    end

    def import_row(data, run)
      cinema = cinemas_by_slug[data.cinema_site_slug]
      return skip! if cinema.nil? || data.starts_at.blank? || data.raw_title.blank?

      match = Films::Matcher.call(raw_title: data.raw_title, chain: chain)
      return skip! if match.film.nil?

      kind = Films::KindInference.call(film: match.film, tokens: match.normalized.tokens,
                                       showing_date: data.starts_at.to_date)
      release = Releases::Resolver.call(film: match.film, kind: kind, date: data.starts_at.to_date)

      persist(data, cinema: cinema, release: release, run: run,
                    formats: (match.normalized.tokens + Array(data.formats)).uniq)
      @seen_cinema_ids |= [ cinema.id ]
    end

    def persist(data, cinema:, release:, run:, formats:)
      showing = Showing.find_or_initialize_by(
        cinema_id: cinema.id, release_id: release.id,
        starts_at: data.starts_at, screen_name: data.screen_name.to_s
      )
      was_new = showing.new_record?

      showing.assign_attributes(
        formats: formats,
        booking_url: data.booking_url,
        external_id: data.external_id,
        scrape_run: run,
        withdrawn_at: nil
      )
      showing.save!

      was_new ? @created += 1 : @updated += 1
    end

    # Listings that vanished are flagged, never deleted: a cancelled 70mm
    # screening should leave a trace rather than silently disappear. Only
    # cinemas this run actually returned data for are pruned, so a scraper that
    # returns nothing for a venue does not wipe that venue's listings.
    def withdraw_unseen(run)
      return if seen_cinema_ids.empty?

      # Only showings still ahead of us can be withdrawn. A screening that
      # already happened is absent from today's listings because it is over,
      # not because it was cancelled, and withdrawing it would misrecord it.
      # Use IS DISTINCT FROM to include NULL scrape_run_ids (orphaned showings
      # from pruned runs).
      Showing.live
             .upcoming
             .where(cinema_id: seen_cinema_ids)
             .where("scrape_run_id IS DISTINCT FROM ?", run.id)
             .update_all(withdrawn_at: Time.current)
    end

    def touch_cinemas
      return if seen_cinema_ids.empty?

      Cinema.where(id: seen_cinema_ids).update_all(last_scraped_at: Time.current)
    end

    def skip!
      @skipped += 1
      nil
    end
  end
end
