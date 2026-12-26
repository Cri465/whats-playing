require "test_helper"

class Showings::ImporterTest < ActiveSupport::TestCase
  class FakeScraper
    attr_reader :cinemas, :from, :to, :open_transactions

    def initialize(rows)
      @rows = rows
    end

    def fetch_showings(cinemas, from:, to:)
      @cinemas = cinemas
      @from = from
      @to = to
      @open_transactions = ActiveRecord::Base.connection.open_transactions
      @rows
    end
  end

  NOW = Time.zone.local(2026, 6, 1, 12, 0, 0)

  setup do
    travel_to NOW
    @chain = chains(:vue)
    @cinema = follow(cinemas(:vue_hull))
    @film = films(:alien)
  end

  def follow(cinema)
    UserCinema.create!(user: users(:jo), cinema: cinema)
    cinema
  end

  def add_cinema(site_slug, **attrs) = @chain.cinemas.create!(name: "Another Vue", site_slug: site_slug, **attrs)

  def row(**attrs)
    Scrapers::ShowingData.new(**{ cinema_site_slug: @cinema.site_slug, raw_title: "Alien", starts_at: NOW + 2.days }.merge(attrs))
  end

  def import(*rows, chain: @chain)
    Showings::Importer.call(chain: chain, scraper: FakeScraper.new(rows))
  end

  def tables_written(&)
    tables = Set.new
    record = ->(*, payload) { tables << $1 if payload[:sql] =~ /\A\s*(?:INSERT INTO|UPDATE|DELETE FROM) "(\w+)"/ }
    ActiveSupport::Notifications.subscribed(record, "sql.active_record", &)
    tables.sort
  end

  def queries(table: nil, &)
    count = 0
    record = ->(*, payload) { count += 1 if payload[:name] != "SCHEMA" && (table.nil? || payload[:sql].include?(%("#{table}"))) }
    ActiveSupport::Notifications.subscribed(record, "sql.active_record", &)
    count
  end

  test "a title is looked up once, however many showings it has" do
    listing = ->(count) { Array.new(count) { |i| row(starts_at: day(1) + i.minutes, film: Scrapers::FilmData.new(title: "Alien", identifiers: { "odeon" => "HO1" })) } }
    import(*listing.(1))
    one = %w[film_aliases film_identifiers].map { |table| queries(table: table) { import(*listing.(1)) } }
    many = %w[film_aliases film_identifiers].map { |table| queries(table: table) { import(*listing.(10)) } }
    assert_equal one, many
  end

  test "more showings of the same films take no more queries, new, changed or unchanged" do
    listing = lambda do |count, **attrs|
      Array.new(count) { |i| row(raw_title: i.even? ? "Alien" : "Hamlet", starts_at: day(1) + i.minutes, **attrs) }
    end
    import(*listing.(2)) # the titles' aliases
    measure = lambda do |count|
      Release.where(film: films(:alien, :hamlet)).destroy_all
      [ {}, {}, { booking_url: "https://example.com/new" } ].map { |attrs| queries { import(*listing.(count, **attrs)) } }
    end

    assert_equal measure.(4), measure.(40)
    assert_equal 40, Showing.where(booking_url: "https://example.com/new").count
  end

  test "a row's film ids find its film and attach the new ones" do
    @film.identifiers.create!(scheme: "odeon", value: "HO1")
    import(row(raw_title: "Completely Different", film: Scrapers::FilmData.new(identifiers: { "odeon" => "HO1", "moviexchange" => "MX1" })))
    assert_equal @film, @cinema.showings.sole.release.film
    assert_equal [ "HO1", "MX1" ], @film.identifiers.order(:scheme).pluck(:value).sort
  end

  test "a row with film data creates its film and showing" do
    data = Scrapers::FilmData.new(title: "Dune: Part Three", year: 2026, identifiers: { "odeon" => "HO9" })
    assert_difference -> { Film.count }, 1 do
      run = import(row(raw_title: "Dune: Part Three", film: data))
      assert_equal 1, run.showings_created
    end
    assert_equal "Dune: Part Three", @cinema.showings.sole.release.film.title
  end

  test "saves the film start time" do
    film_starts_at = NOW + 2.days + 20.minutes
    import(row(film_starts_at: film_starts_at))
    assert_equal film_starts_at, @cinema.showings.sole.film_starts_at

    import(row(film_starts_at: nil))
    assert_nil @cinema.showings.sole.film_starts_at
  end

  test "saves whether the screen is premium, and updates it" do
    import(row(premium_screen: true))
    assert_equal true, @cinema.showings.sole.premium_screen

    import(row)
    assert_equal false, @cinema.showings.sole.premium_screen
  end

  test "saves a showing with its release, run, formats, booking url and external id" do
    run = import(row(raw_title: "Alien - 4K restoration", formats: [ "4K restoration", "35mm" ], screen_name: "Screen 1",
                     booking_url: "https://example.com/b/1", external_id: "x1"))

    showing = @cinema.showings.sole
    assert_equal @cinema, showing.cinema
    assert_equal run, showing.scrape_run
    assert_equal @film, showing.release.film
    assert_equal "re_release", showing.release.kind
    assert_equal [ "4K restoration", "35mm" ], showing.formats
    assert_equal "Screen 1", showing.screen_name
    assert_equal "https://example.com/b/1", showing.booking_url
    assert_equal "x1", showing.external_id
    assert_equal NOW + 2.days, showing.starts_at
  end

  test "the run succeeds with counts and both times" do
    run = import(row)

    assert_equal "succeeded", run.status
    assert_equal @chain, run.chain
    assert_equal 1, run.showings_created
    assert_equal 0, run.showings_updated
    assert_equal NOW, run.started_at
    assert_equal NOW, run.finished_at
    assert run.persisted?
  end

  class RegisteredScraper < Scrapers::Base
    def fetch_showings(_cinemas, from:, to:)
      [ Scrapers::ShowingData.new(cinema_site_slug: "soho", raw_title: "Alien", starts_at: Time.zone.local(2026, 6, 3, 19)) ]
    end
  end

  test "without a scraper it uses the registry" do
    Scrapers::Registry.register("importer_test", RegisteredScraper)
    chain = chains(:curzon)
    chain.update!(scraper_key: "importer_test")
    follow(cinemas(:curzon_soho))

    run = Showings::Importer.call(chain: chain)

    assert_equal "succeeded", run.status
    assert_equal 1, cinemas(:curzon_soho).showings.count
  end

  test "importing the same listing twice writes to nothing but the run and the cinema" do
    listing = row(raw_title: "Alien - 4K restoration", screen_name: "Screen 1", formats: [ "35mm" ], external_id: "x1",
                  booking_url: "https://example.com/b/1", film_starts_at: NOW + 2.days + 20.minutes, premium_screen: true,
                  film: Scrapers::FilmData.new(title: "Alien", identifiers: { "odeon" => "HO1" }))
    first = import(listing)
    travel_to NOW + 1.hour

    run = nil
    assert_equal %w[cinemas scrape_runs], tables_written { run = import(listing) }

    assert_equal [ 0, 0, 0 ], [ run.showings_created, run.showings_updated, run.showings_skipped ]
    assert_equal first, @cinema.showings.sole.scrape_run
    assert_equal NOW + 1.hour, @cinema.reload.last_scraped_at
  end

  test "only a changed showing counts as updated and gets the run" do
    first = import(row(starts_at: day(2)), row(starts_at: day(3)))
    run = import(row(starts_at: day(2)), row(starts_at: day(3), booking_url: "https://example.com/new"))

    assert_equal [ 0, 1 ], [ run.showings_created, run.showings_updated ]
    assert_equal [ first, run ], @cinema.showings.order(:starts_at).map(&:scrape_run)
  end

  test "a showing listed twice in one fetch is saved and counted once" do
    run = import(row, row)
    assert_equal [ 1, 0, 0 ], [ run.showings_created, run.showings_updated, run.showings_skipped ]
    assert_equal 1, @cinema.showings.count
  end

  test "a showing listed twice with different details keeps the last" do
    run = import(row(booking_url: "https://example.com/1"), row(booking_url: "https://example.com/2"))
    assert_equal [ 1, 1 ], [ run.showings_created, run.showings_updated ]
    assert_equal "https://example.com/2", @cinema.showings.sole.booking_url
  end

  test "a title that matches nothing is tried again on its next row" do
    data = Scrapers::FilmData.new(title: "Brand New Picture", year: 2026)
    run = import(row(raw_title: "Brand New Picture", starts_at: day(1)),
                 row(raw_title: "Brand New Picture 3D", starts_at: day(2), film: data),
                 row(raw_title: "Brand New Picture", starts_at: day(3)))
    assert_equal [ 2, 1 ], [ run.showings_created, run.showings_skipped ]
    assert_equal [ day(2), day(3) ], @cinema.showings.order(:starts_at).pluck(:starts_at)
    assert_equal "Brand New Picture", FilmAlias.find_by!(raw_title: "Brand New Picture").film.title
  end

  test "the same title with another film's ids goes to that film" do
    other = films(:hamlet)
    other.identifiers.create!(scheme: "odeon", value: "HO2")
    plain = row(starts_at: day(1))
    ids = row(starts_at: day(2), film: Scrapers::FilmData.new(identifiers: { "odeon" => "HO2" }))
    import(plain, ids)
    assert_equal [ @film, other ], @cinema.showings.order(:starts_at).map { |showing| showing.release.film }
  end

  test "two titles of one film share its release" do
    import(row(starts_at: day(1)), row(raw_title: "ALIEN (1979)", starts_at: day(4)), row(starts_at: day(6)))
    assert_equal [ day(1).to_date, day(6).to_date ], alien_window
    assert_equal 3, @film.releases.sole.showings.count
  end

  test "showings are stamped with the time of the import, and keep when they were created" do
    import(row)
    assert_equal [ NOW, NOW ], @cinema.showings.sole.then { |showing| [ showing.created_at, showing.updated_at ] }

    travel_to NOW + 1.hour
    import(row(booking_url: "https://example.com/new"))
    assert_equal [ NOW, NOW + 1.hour ], @cinema.showings.sole.then { |showing| [ showing.created_at, showing.updated_at ] }
  end

  test "importing twice with no screen name adds nothing" do
    [ "", nil ].each do |screen_name|
      import(row(screen_name: screen_name))
      assert_no_difference "Showing.count" do
        import(row(screen_name: screen_name))
      end
    end
  end

  test "a changed booking url is updated" do
    import(row(booking_url: "https://example.com/old"))
    import(row(booking_url: "https://example.com/new"))
    assert_equal "https://example.com/new", @cinema.showings.sole.booking_url
  end

  test "only active, followed cinemas with a site slug are passed to the scraper" do
    follow(add_cinema("closed", active: false))
    follow(add_cinema(nil))
    follow(cinemas(:odeon_hull))
    assert_includes @chain.cinemas, cinemas(:vue_leeds) # followed by nobody
    scraper = FakeScraper.new([])
    Showings::Importer.call(chain: @chain, scraper: scraper)
    assert_equal [ @cinema ], scraper.cinemas
  end

  test "given cinemas are kept to the active, followed cinemas with a site slug" do
    other = follow(cinemas(:vue_leeds))
    unfollowed = add_cinema("unfollowed")
    elsewhere = follow(cinemas(:odeon_hull))
    scraper = FakeScraper.new([])
    Showings::Importer.call(chain: @chain, scraper: scraper, cinemas: Cinema.where(id: [ other, unfollowed, elsewhere ]))
    assert_equal [ other ], scraper.cinemas
  end

  test "the scraper is asked for today to 364 days ahead" do
    scraper = FakeScraper.new([])
    Showings::Importer.call(chain: @chain, scraper: scraper)
    assert_equal Date.new(2026, 6, 1), scraper.from
    assert_equal Date.new(2027, 5, 31), scraper.to
  end

  # Each test runs inside its own transaction, so the count before the call is
  # the baseline: the importer must not have added one when it fetches.
  test "the fetch runs with no transaction open" do
    scraper = FakeScraper.new([ row ])
    baseline = ActiveRecord::Base.connection.open_transactions
    Showings::Importer.call(chain: @chain, scraper: scraper)
    assert_equal baseline, scraper.open_transactions
  end

  test "with no cinemas to fetch the scraper isn't called" do
    chain = chains(:curzon)
    cinemas(:curzon_soho).update!(site_slug: nil)
    scraper = Object.new
    scraper.define_singleton_method(:fetch_showings) { |_, **| raise "called" }
    run = Showings::Importer.call(chain: chain, scraper: scraper)
    assert_equal "succeeded", run.status
  end

  test "rows are processed in start time order so a run of days is one release" do
    import(row(starts_at: NOW + 40.days), row(starts_at: NOW + 20.days), row(starts_at: NOW))
    assert_equal 1, @film.releases.count
    assert_equal 3, @cinema.showings.count
  end

  test "unusable rows are each skipped and counted, and the others are saved" do
    run = import(
      row(cinema_site_slug: "nowhere", raw_title: "Venue Unknown Film"),
      row(raw_title: "  "),
      row(raw_title: nil),
      row(starts_at: nil),
      row(raw_title: "Completely Unmatched Picture"),
      row
    )

    assert_equal "succeeded", run.status
    assert_equal 5, run.showings_skipped
    assert_equal 1, run.showings_created
    assert_equal 1, @cinema.showings.count
  end

  test "an unmatched film leaves an unmatched alias" do
    import(row(raw_title: "Completely Unmatched Picture"))
    assert_nil FilmAlias.find_by!(source_chain: @chain, raw_title: "Completely Unmatched Picture").film
  end

  test "a row from an unknown venue never creates an alias" do
    import(row(cinema_site_slug: "nowhere", raw_title: "Venue Unknown Film"))
    assert_not FilmAlias.exists?(raw_title: "Venue Unknown Film")
  end

  class RaisingScraper
    def initialize(error)
      @error = error
    end

    def fetch_showings(_cinemas, **) = raise(@error)
  end

  class BrokenRow < Scrapers::ShowingData
    def formats = raise("bad formats")
  end

  # Stands in for a TMDB check merging the film away while an import saves.
  class MergesFilm < Scrapers::ShowingData
    def formats
      Film.find_by!(title: "Alien").delete
      super
    end
  end

  test "a film merged away during the save gives a failure worth retrying" do
    merging = MergesFilm.new(cinema_site_slug: @cinema.site_slug, raw_title: "Alien", starts_at: day(1))
    run = import(merging, row(raw_title: "Alien + Q&A", starts_at: day(2)))
    assert_equal "failed", run.status
    assert run.temporary_failure?, run.error_message
  end

  def assert_failed(run, error_class, message)
    assert_equal "failed", run.reload.status
    assert_match(/\A#{Regexp.escape(error_class)}: #{Regexp.escape(message)}.* \(.+:\d+/, run.error_message)
    assert_equal NOW, run.finished_at
  end

  test "a scraper that raises gives a failed run" do
    run = Showings::Importer.call(chain: @chain, scraper: RaisingScraper.new(RuntimeError.new("site down")))
    assert_failed run, "RuntimeError", "site down"
    assert_equal 0, @cinema.showings.count
  end

  test "a scraper raising NotImplementedError gives a failed run" do
    run = Showings::Importer.call(chain: @chain, scraper: RaisingScraper.new(NotImplementedError.new("nope")))
    assert_failed run, "NotImplementedError", "nope"
  end

  test "an unknown scraper key gives a failed run" do
    chain = chains(:curzon)
    chain.update!(scraper_key: "no_such_scraper")
    follow(cinemas(:curzon_soho))
    run = Showings::Importer.call(chain: chain)
    assert_failed run, "Scrapers::UnknownScraper", "No scraper registered"
  end

  test "an error after the first row is saved rolls the run back and leaves earlier showings alone" do
    earlier = alien_showing(scrape_run: ScrapeRun.create!(chain: @chain, status: "succeeded"))
    broken = BrokenRow.new(cinema_site_slug: @cinema.site_slug, raw_title: "Alien", starts_at: NOW + 3.days)

    run = nil
    assert_no_difference "Showing.count" do
      run = import(row, broken)
    end

    assert_failed run, "RuntimeError", "bad formats"
    assert_equal 0, run.showings_created
    assert_equal [ earlier.release ], @film.releases.to_a
    assert_equal earlier.attributes, earlier.reload.attributes
  end

  def alien_showing(cinema: @cinema, starts_at: NOW + 2.days, **attrs)
    release = @film.releases.create!(kind: "re_release", starts_on: Date.new(2026, 6, 1))
    Showing.create!(cinema: cinema, starts_at: starts_at, release: release, **attrs)
  end

  test "an upcoming showing missing from the next run is withdrawn, not deleted" do
    import(row(starts_at: NOW + 2.days), row(starts_at: NOW + 3.days))
    gone = Showing.find_by!(starts_at: NOW + 3.days)

    import(row(starts_at: NOW + 2.days))

    assert_equal NOW, gone.reload.withdrawn_at
    assert_nil Showing.find_by!(starts_at: NOW + 2.days).withdrawn_at
  end

  test "a withdrawn showing returns when listed again" do
    import(row(starts_at: NOW + 2.days), row(starts_at: NOW + 3.days))
    import(row(starts_at: NOW + 2.days))
    import(row(starts_at: NOW + 2.days), row(starts_at: NOW + 3.days))
    assert_equal 2, @cinema.showings.live.count
  end

  test "a showing 200 days ahead is imported, and withdrawn once it is no longer listed" do
    import(row, row(starts_at: NOW + 200.days))
    far = @cinema.showings.find_by!(starts_at: NOW + 200.days)
    assert_nil far.withdrawn_at

    import(row)

    assert_equal NOW, far.reload.withdrawn_at
  end

  test "a film on now and again in five months gets two releases" do
    import(row, row(starts_at: NOW + 5.months))

    assert_equal [ Date.new(2026, 6, 3), Date.new(2026, 11, 1) ], @film.releases.order(:starts_on).pluck(:starts_on)
  end

  test "past showings are never withdrawn" do
    past = alien_showing(starts_at: NOW - 1.day)
    import(row)
    assert_nil past.reload.withdrawn_at
  end

  test "a showing whose scrape run is null is withdrawn" do
    orphan = alien_showing(scrape_run: nil)
    import(row(starts_at: NOW + 5.days))
    assert_equal NOW, orphan.reload.withdrawn_at
  end

  test "a fetched cinema with no rows has its upcoming showings withdrawn" do
    other = follow(cinemas(:vue_leeds))
    gone = alien_showing(cinema: other)
    import(row)
    assert_equal NOW, gone.reload.withdrawn_at
  end

  test "a showing after the window is not withdrawn" do
    later = alien_showing(starts_at: NOW + 400.days)
    import(row)
    assert_nil later.reload.withdrawn_at
  end

  test "an upcoming showing at the end of the last day, missing from the fetch, is withdrawn" do
    edge = alien_showing(starts_at: Time.zone.local(2027, 5, 31, 23, 30))
    import(row)
    assert_equal NOW, edge.reload.withdrawn_at
  end

  test "an upcoming showing just after the last day stays live" do
    after = alien_showing(starts_at: Time.zone.local(2027, 6, 1, 0, 30))
    import(row)
    assert_nil after.reload.withdrawn_at
  end

  test "a completely empty fetch withdraws all the chain's upcoming showings" do
    other = follow(cinemas(:vue_leeds))
    shows = [ alien_showing, alien_showing(cinema: other) ]
    import
    assert shows.all? { |showing| showing.reload.withdrawn_at }
  end

  test "other chains are untouched" do
    cinemas(:curzon_soho).update!(site_slug: @cinema.site_slug)
    elsewhere = alien_showing(cinema: cinemas(:curzon_soho))
    import
    assert_nil elsewhere.reload.withdrawn_at
  end

  test "a skipped row protects the showing at the same cinema, time and screen" do
    import(row(screen_name: "Screen 1"), row(starts_at: NOW + 3.days, screen_name: "Screen 1"), row(starts_at: NOW + 4.days, screen_name: "Screen 1"))

    import(row(starts_at: NOW + 4.days, screen_name: "Screen 1"),
           row(raw_title: "Alien Reworded Beyond Recognition", screen_name: "Screen 1"),
           row(raw_title: "Alien Reworded Beyond Recognition", starts_at: NOW + 3.days, screen_name: "Screen 2"))

    assert_nil Showing.find_by!(starts_at: NOW + 2.days).withdrawn_at
    assert_equal NOW, Showing.find_by!(starts_at: NOW + 3.days).withdrawn_at
  end

  test "a skipped row at another time doesn't protect a showing" do
    import(row(screen_name: "Screen 1"), row(starts_at: NOW + 4.days))
    import(row(starts_at: NOW + 4.days), row(raw_title: "Alien Reworded Beyond Recognition", starts_at: NOW + 2.days + 1.hour, screen_name: "Screen 1"))
    assert_equal NOW, Showing.find_by!(starts_at: NOW + 2.days).withdrawn_at
  end

  test "withdrawing the last showing moves ends_on to the last live one" do
    import(row(starts_at: NOW + 2.days), row(starts_at: NOW + 3.days), row(starts_at: NOW + 4.days))
    import(row(starts_at: NOW + 2.days), row(starts_at: NOW + 3.days))
    assert_equal (NOW + 3.days).to_date, @film.releases.sole.ends_on
    assert_equal (NOW + 2.days).to_date, @film.releases.sole.starts_on
  end

  test "ends_on uses the London date" do
    late = Time.zone.local(2026, 6, 10, 23, 30)
    import(row(starts_at: NOW + 2.days), row(starts_at: late), row(starts_at: late + 1.day))
    import(row(starts_at: NOW + 2.days), row(starts_at: late))
    assert_equal Date.new(2026, 6, 10), @film.releases.sole.ends_on
  end

  test "withdrawing the first showing moves starts_on" do
    import(row(starts_at: NOW + 2.days), row(starts_at: NOW + 3.days), row(starts_at: NOW + 4.days))
    import(row(starts_at: NOW + 3.days), row(starts_at: NOW + 4.days))
    assert_equal (NOW + 3.days).to_date, @film.releases.sole.starts_on
    assert_equal (NOW + 4.days).to_date, @film.releases.sole.ends_on
  end

  test "with no live showings left the window is unchanged" do
    import(row(starts_at: NOW + 2.days), row(starts_at: NOW + 3.days))
    import
    release = @film.releases.sole
    assert_equal (NOW + 2.days).to_date, release.starts_on
    assert_equal (NOW + 3.days).to_date, release.ends_on
  end

  def day(n) = NOW + n.days

  def alien_window = Release.where(film: @film, kind: "re_release").sole.then { |release| [ release.starts_on, release.ends_on ] }

  test "a release with no live showings that is listed again restarts its window at the new showing" do
    import(row(starts_at: day(1)), row(starts_at: day(8)))
    import(row(raw_title: "Hamlet", starts_at: day(2)))
    import(row(starts_at: day(2)))
    assert_equal [ day(2).to_date, day(2).to_date ], alien_window
  end

  test "later rows widen a restarted window" do
    import(row(starts_at: day(1)), row(starts_at: day(8)))
    import(row(raw_title: "Hamlet", starts_at: day(2)))
    import(row(starts_at: day(5)), row(starts_at: day(2)))
    assert_equal [ day(2).to_date, day(5).to_date ], alien_window
  end

  test "an empty fetch followed by a shorter list gives the shorter window" do
    import(row(starts_at: day(1)), row(starts_at: day(8)))
    import
    import(row(starts_at: day(3)))
    assert_equal [ day(3).to_date, day(3).to_date ], alien_window
  end

  test "a title that goes to a special release and back gives the first release the shorter window" do
    import(row(starts_at: day(3)), row(starts_at: day(4)), row(starts_at: day(5)))
    import(row(raw_title: "Alien + Q&A", starts_at: day(3)))
    assert_equal 2, @film.releases.count
    import(row(starts_at: day(4)))
    assert_equal [ day(4).to_date, day(4).to_date ], alien_window
  end

  test "a release that still has a live showing keeps its window when another is added inside it" do
    import(row(starts_at: day(2)), row(starts_at: day(9)))
    import(row(starts_at: day(2)), row(starts_at: day(9)), row(starts_at: day(5)))
    assert_equal [ day(2).to_date, day(9).to_date ], alien_window
  end

  test "releases that lost nothing aren't touched" do
    import(row(starts_at: NOW + 2.days), row(starts_at: NOW + 3.days), row(raw_title: "Hamlet", starts_at: NOW + 2.days))
    untouched = Release.find_by!(film: Film.find_by!(title: "Hamlet"))
    stamp = untouched.updated_at
    travel_to NOW + 1.hour

    import(row(starts_at: NOW + 2.days), row(raw_title: "Hamlet", starts_at: NOW + 2.days))

    assert_equal stamp, untouched.reload.updated_at
    assert_equal (NOW + 2.days).to_date, Release.find_by!(film: @film).ends_on
  end

  class FailsAfterWithdrawing < Showings::Importer
    private

    def withdraw_unseen(...)
      super
      raise "after withdrawing"
    end
  end

  test "an error after the withdrawal step rolls back withdrawals, windows and last_scraped_at" do
    import(row(starts_at: day(2)), row(starts_at: day(3)))
    travel_to NOW + 1.hour

    run = FailsAfterWithdrawing.call(chain: @chain, scraper: FakeScraper.new([ row(starts_at: day(2)) ]))

    assert_equal "failed", run.reload.status
    assert_match(/\ARuntimeError: after withdrawing/, run.error_message)
    assert_equal 2, @cinema.showings.live.count
    assert_equal [ day(2).to_date, day(3).to_date ], [ @film.releases.sole.starts_on, @film.releases.sole.ends_on ]
    assert_equal NOW, @cinema.reload.last_scraped_at
  end

  test "a successful run sets last_scraped_at on every cinema fetched, including one with no rows" do
    other = follow(cinemas(:vue_leeds))
    unfetched = follow(add_cinema("closed", active: false))
    import(row)
    assert_equal NOW, @cinema.reload.last_scraped_at
    assert_equal NOW, other.reload.last_scraped_at
    assert_nil unfetched.reload.last_scraped_at
  end

  test "sets first_scraped_at once" do
    import(row)
    assert_equal NOW, @cinema.reload.first_scraped_at
    travel_to NOW + 1.day
    import(row)
    assert_equal NOW, @cinema.reload.first_scraped_at
    assert_equal NOW + 1.day, @cinema.last_scraped_at
  end

  test "a failed run doesn't set last_scraped_at" do
    Showings::Importer.call(chain: @chain, scraper: RaisingScraper.new(RuntimeError.new("down")))
    assert_nil @cinema.reload.last_scraped_at
  end

  test "an ongoing wide run stays wide across New Year" do
    travel_to Time.zone.local(2025, 12, 27, 12)
    film = Film.create!(title: "Winter Film", year: 2024)
    first = Time.zone.local(2025, 12, 28, 18)
    last = Time.zone.local(2026, 1, 4, 18)

    import(row(raw_title: "Winter Film", starts_at: first), row(raw_title: "Winter Film", starts_at: last))

    release = film.releases.sole
    assert_equal "wide", release.kind
    assert_equal Date.new(2025, 12, 28), release.starts_on
    assert_equal Date.new(2026, 1, 4), release.ends_on
    assert_equal 2, release.showings.count
  end

  test "an old film first listed in the new year with no earlier run is a re_release" do
    travel_to Time.zone.local(2025, 12, 27, 12)
    film = Film.create!(title: "Winter Film", year: 2024)

    import(row(raw_title: "Winter Film", starts_at: Time.zone.local(2026, 1, 5, 18)))

    assert_equal "re_release", film.releases.sole.kind
  end

  test "a gap of 22 days ends the ongoing wide run" do
    travel_to Time.zone.local(2025, 12, 27, 12)
    Film.create!(title: "Winter Film", year: 2024)
    first = Time.zone.local(2025, 12, 28, 18)
    later = Time.zone.local(2026, 1, 19, 18)

    import(row(raw_title: "Winter Film", starts_at: first), row(raw_title: "Winter Film", starts_at: later))

    assert_equal "re_release", Showing.find_by!(starts_at: later).release.kind
    assert_equal "wide", Showing.find_by!(starts_at: first).release.kind
  end
end
