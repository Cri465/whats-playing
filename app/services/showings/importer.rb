module Showings
  # The only code that writes showings: runs a chain's scraper, matches each row
  # to a film and release, and saves it.
  class Importer
    WINDOW_DAYS = 14

    def self.call(chain:, scraper: nil) = new(chain, scraper).call

    def initialize(chain, scraper)
      @chain = chain
      @scraper = scraper
    end

    def call
      @run = @chain.scrape_runs.create!(status: "running", started_at: Time.current)
      ActiveRecord::Base.transaction { import }
      @run.update!(status: "succeeded", finished_at: Time.current)
      @run
    rescue StandardError, NotImplementedError => e
      fail_run(e)
    end

    private

    # The run row was made outside the transaction, so it survives the rollback;
    # reloading drops the counts the rollback undid.
    def fail_run(error)
      @run.reload.update!(status: "failed", finished_at: Time.current,
                          error_message: "#{error.class}: #{error.message} (#{error.backtrace&.first})")
      @run
    end

    def import
      cinemas = @chain.cinemas.active.where.not(site_slug: nil).followed.to_a
      return if cinemas.empty?

      @cinemas_by_slug = cinemas.index_by(&:site_slug)
      scraper = @scraper || Scrapers::Registry.for(@chain)
      from = Time.zone.today
      @to = from + WINDOW_DAYS - 1
      rows = scraper.fetch_showings(cinemas, from: from, to: @to)
      usable, unusable = rows.partition { |row| @cinemas_by_slug.key?(row.cinema_site_slug) && row.raw_title.present? && row.starts_at }
      @seen_ids = []
      @skipped_keys = Set.new
      unusable.each { |row| skip(row) }
      @covered_cinema_ids = Set.new
      usable.sort_by(&:starts_at).each { |row| save(row) }
      withdraw_unseen(cinemas, covered_all: rows.empty?)
      Cinema.where(id: cinemas).update_all(last_scraped_at: Time.current)
    end

    # Future showings in the window this run didn't see, at cinemas it covered.
    # Compares ids, not scrape runs, so showings whose run was deleted can be
    # withdrawn too.
    def withdraw_unseen(cinemas, covered_all:)
      covered_ids = covered_all ? cinemas.map(&:id) : @covered_cinema_ids.to_a
      missing = Showing.live.upcoming.where(cinema_id: covered_ids).where(starts_at: ...(@to + 1).in_time_zone.beginning_of_day)
                       .where.not(id: @seen_ids)
      missing = missing.reject { |showing| @skipped_keys.include?([ showing.cinema_id, showing.starts_at.to_i, showing.screen_name ]) }
      Showing.where(id: missing).update_all(withdrawn_at: Time.current)
      shrink_windows(missing.map(&:release_id).uniq)
    end

    # "Until at least" must stay true: a release's window is its live showings.
    def shrink_windows(release_ids)
      Release.where(id: release_ids).find_each do |release|
        dates = release.showings.live.pluck(:starts_at).map { |time| time.in_time_zone.to_date }
        next if dates.empty?

        release.update!(starts_on: dates.min, ends_on: dates.max)
      end
    end

    # A release with nothing live keeps its old window until it is reused;
    # then the window starts again from the showing that revives it.
    def restart_window(release, date)
      release.update!(starts_on: date, ends_on: date)
    end

    # A skipped row still sees whatever is showing at its cinema, time and screen,
    # so a reworded title doesn't withdraw a screening that is still on.
    def skip(row)
      @run.increment!(:showings_skipped)
      cinema = @cinemas_by_slug[row.cinema_site_slug]
      @skipped_keys << [ cinema.id, row.starts_at.to_i, row.screen_name.to_s ] if cinema && row.starts_at
    end

    def save(row)
      cinema = @cinemas_by_slug.fetch(row.cinema_site_slug)
      match = Films::Matcher.call(raw_title: row.raw_title, chain: @chain, film_data: row.film)
      return skip(row) unless match.film

      tokens = match.normalized.tokens
      date = row.starts_at.in_time_zone.to_date
      ongoing_wide = Releases::Resolver.within_reach?(film: match.film, kind: "wide", date: date)
      kind = Films::KindInference.call(film: match.film, tokens: tokens, showing_date: date, ongoing_wide: ongoing_wide)
      release = Releases::Resolver.call(film: match.film, kind: kind, date: date)
      restart_window(release, date) if release.showings.live.none?

      showing = Showing.find_or_initialize_by(cinema: cinema, release: release, starts_at: row.starts_at, screen_name: row.screen_name.to_s)
      created = showing.new_record?
      showing.update!(scrape_run: @run, formats: (tokens + row.formats).uniq, booking_url: row.booking_url, external_id: row.external_id, film_starts_at: row.film_starts_at, withdrawn_at: nil)
      @seen_ids << showing.id
      @covered_cinema_ids << cinema.id
      @run.increment!(created ? :showings_created : :showings_updated)
    end
  end
end
