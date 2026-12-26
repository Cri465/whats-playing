module Showings
  # The only code that writes showings: runs a chain's scraper, matches each row
  # to a film and release, and saves it.
  class Importer
    WINDOW_DAYS = 365
    # Any fixed number, used for no other advisory lock.
    SAVE_LOCK = 20_261_223
    WRITE_SIZE = 1_000

    # cinemas, when given, only narrows the cinemas it would fetch anyway.
    def self.call(chain:, scraper: nil, cinemas: nil) = new(chain, scraper, cinemas).call

    def initialize(chain, scraper, cinemas)
      @chain = chain
      @scraper = scraper
      @given_cinemas = cinemas
    end

    def call
      @run = @chain.scrape_runs.create!(status: "running", started_at: Time.current)
      rows = fetch
      ActiveRecord::Base.transaction do
        wait_for_other_imports
        import(rows)
      end
      @run.succeed!(showings_created: @created, showings_updated: @updated, showings_skipped: @skipped)
      @run
    rescue StandardError, NotImplementedError => e
      @run.fail!(e)
      @run
    end

    private

    # The network fetch, kept outside the transaction.
    def fetch
      from = Time.zone.today
      @to = from + WINDOW_DAYS - 1
      scope = @chain.cinemas.scrapable.followed
      scope = scope.where(id: @given_cinemas) if @given_cinemas
      @cinemas = scope.to_a
      return [] if @cinemas.empty?

      scraper = @scraper || Scrapers::Registry.for(@chain)
      scraper.fetch_showings(@cinemas, from: from, to: @to)
    end

    # Imports share titles, films and releases, even across chains, and can't see
    # what another is still adding. So they save one at a time: the lock is held
    # until the transaction ends.
    def wait_for_other_imports
      ActiveRecord::Base.connection.execute("SELECT pg_advisory_xact_lock(#{SAVE_LOCK})")
    end

    def import(rows)
      @cinemas_by_slug = @cinemas.index_by(&:site_slug)
      usable, unusable = rows.partition { |row| @cinemas_by_slug.key?(row.cinema_site_slug) && row.raw_title.present? && row.starts_at }
      @created = @updated = @skipped = 0
      @seen_ids = []
      @skipped_keys = Set.new
      @matches = {}
      @films = {}
      @live_release_ids = Set.new
      @showings = known_showings(usable)
      @changed = {}
      unusable.each { |row| skip(row) }
      usable.sort_by(&:starts_at).each { |row| save(row) }
      write_changed
      withdraw_unseen(@cinemas)
      now = Time.current
      Cinema.where(id: @cinemas).update_all(last_scraped_at: now)
      Cinema.where(id: @cinemas, first_scraped_at: nil).update_all(first_scraped_at: now)
    end

    # Future showings in the window this run didn't see, at the cinemas it
    # fetched: a successful fetch covers every cinema asked, even one with no
    # rows. Compares ids, not scrape runs, so showings whose run was deleted can
    # be withdrawn too.
    def withdraw_unseen(cinemas)
      missing = Showing.live.upcoming.where(cinema: cinemas).where(starts_at: ...(@to + 1).in_time_zone.beginning_of_day)
                       .where.not(id: @seen_ids)
      missing = missing.reject { |showing| @skipped_keys.include?([ showing.cinema_id, showing.starts_at.to_i, showing.screen_name ]) }
      return if missing.empty?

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
      @skipped += 1
      cinema = @cinemas_by_slug[row.cinema_site_slug]
      @skipped_keys << [ cinema.id, row.starts_at.to_i, row.screen_name.to_s ] if cinema && row.starts_at
    end

    # The film for the row's title, looked up again only if the row says something
    # else about its film than the title's last row did. A title that matched
    # nothing is always retried: a later row may have created its film.
    def match(row)
      film_data, found = @matches[row.raw_title]
      return found if found&.film && film_data == row.film

      Films::Matcher.call(raw_title: row.raw_title, chain: @chain, film_data: row.film)
                    .tap { |result| @matches[row.raw_title] = [ row.film, result ] }
    end

    # A showing that hasn't changed is only noted as seen, so its scrape_run is
    # the run that last changed it.
    def save(row)
      cinema = @cinemas_by_slug.fetch(row.cinema_site_slug)
      match = match(row)
      return skip(row) unless match.film

      film = @films[match.film.id] ||= match.film
      tokens = match.normalized.tokens
      release = release_for(film, tokens, row.starts_at.in_time_zone.to_date)

      key = showing_key(cinema.id, release.id, row.starts_at, row.screen_name.to_s)
      known = @showings[key]
      showing = known || (@showings[key] = Showing.new(cinema_id: cinema.id, release_id: release.id, starts_at: row.starts_at, screen_name: row.screen_name))
      before = showing.attributes
      showing.assign_attributes(formats: (tokens + row.formats).uniq, booking_url: row.booking_url, external_id: row.external_id, film_starts_at: row.film_starts_at, premium_screen: row.premium_screen, withdrawn_at: nil)
      @seen_ids << showing.id if showing.persisted?
      return if known && showing.attributes == before

      known ? @updated += 1 : @created += 1
      @changed[key] = showing
    end

    def release_for(film, tokens, date)
      ongoing_wide = Releases::Resolver.within_reach?(film: film, kind: "wide", date: date)
      kind = Films::KindInference.call(film: film, tokens: tokens, showing_date: date, ongoing_wide: ongoing_wide)
      release = Releases::Resolver.call(film: film, kind: kind, date: date)
      # Asked once per release: it has a live showing as soon as this row is saved.
      restart_window(release, date) if @live_release_ids.add?(release.id) && release.showings.live.none?
      release
    end

    # The saved showings these rows could be, withdrawn ones included, by key.
    def known_showings(rows)
      return {} if rows.empty?

      Showing.where(cinema: @cinemas, starts_at: Range.new(*rows.map(&:starts_at).minmax))
             .index_by { |showing| showing_key(showing.cinema_id, showing.release_id, showing.starts_at, showing.screen_name) }
    end

    # What makes a showing unique. The database keeps times to the microsecond.
    def showing_key(cinema_id, release_id, starts_at, screen_name)
      [ cinema_id, release_id, starts_at.to_time.floor(6).to_r, screen_name ]
    end

    # Writes the new and changed showings together. This skips validations: the
    # rows' start times are checked, and the keys are unique.
    def write_changed
      now = Time.current
      @changed.values.each_slice(WRITE_SIZE) do |showings|
        rows = showings.map do |showing|
          showing.attributes.except("id").merge("scrape_run_id" => @run.id, "created_at" => showing.created_at || now, "updated_at" => now)
        end
        @seen_ids.concat(Showing.upsert_all(rows, unique_by: :index_showings_uniqueness).rows.flatten)
      end
    end
  end
end
