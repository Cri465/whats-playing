require "test_helper"

class CinemaTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  test "chain and name are required" do
    cinema = Cinema.new
    assert_not cinema.valid?
    assert_includes cinema.errors[:chain], "must exist"
    assert_includes cinema.errors[:name], "can't be blank"
  end

  test "a cinema is active by default" do
    assert Cinema.new.active
  end

  test "the same site_slug is invalid within a chain" do
    cinema = Cinema.new(chain: chains(:odeon), name: "Other", site_slug: cinemas(:odeon_hull).site_slug)
    assert_not cinema.valid?
    assert_includes cinema.errors[:site_slug], "has already been taken"
  end

  test "the database also rejects the same site_slug within a chain" do
    cinema = Cinema.new(chain: chains(:odeon), name: "Other", site_slug: cinemas(:odeon_hull).site_slug)
    assert_raises(ActiveRecord::RecordNotUnique) { cinema.save!(validate: false) }
  end

  test "the same site_slug is fine across chains" do
    assert Cinema.new(chain: chains(:vue), name: "Other", site_slug: cinemas(:odeon_hull).site_slug).valid?
  end

  test "two cinemas in a chain can both have no site_slug" do
    chains(:vue).cinemas.create!(name: "One", site_slug: nil)
    assert_nothing_raised { chains(:vue).cinemas.create!(name: "Two", site_slug: nil) }
  end

  test "a blank site_slug is saved as null" do
    one = chains(:vue).cinemas.create!(name: "One", site_slug: "")
    two = chains(:vue).cinemas.create!(name: "Two", site_slug: "  ")
    assert_equal [ nil, nil ], [ one, two ].map { |cinema| cinema.reload.site_slug }
  end

  test "latitude must be between -90 and 90" do
    assert_not Cinema.new(latitude: 91).tap(&:valid?).errors[:latitude].empty?
    assert Cinema.new(latitude: 90).tap(&:valid?).errors[:latitude].empty?
  end

  test "longitude must be between -180 and 180" do
    assert_not Cinema.new(longitude: -181).tap(&:valid?).errors[:longitude].empty?
    assert Cinema.new(longitude: -180).tap(&:valid?).errors[:longitude].empty?
  end

  test "coordinates are optional" do
    assert chains(:vue).cinemas.create!(name: "Somewhere", latitude: nil, longitude: nil).persisted?
  end

  test "geocoded needs both coordinates" do
    cinemas(:vue_hull).update!(latitude: nil)
    cinemas(:vue_leeds).update!(longitude: nil)
    cinemas(:curzon_soho).update!(latitude: nil, longitude: nil)
    assert_equal [ cinemas(:odeon_hull) ], Cinema.geocoded.to_a
  end

  test "active returns only active cinemas" do
    cinemas(:vue_hull).update!(active: false)
    assert_equal cinemas(:odeon_hull, :vue_leeds, :curzon_soho).to_set, Cinema.active.to_set
  end

  test "deleting a chain deletes its cinemas" do
    vue = chains(:vue)
    assert_difference -> { vue.cinemas.count } => -2, -> { Cinema.count } => -2 do
      vue.destroy
    end
  end

  test "the database deletes cinemas when a chain is deleted without callbacks" do
    vue = chains(:vue)
    assert_difference -> { vue.cinemas.count } => -2, -> { Cinema.count } => -2 do
      vue.delete
    end
  end

  test "followed gives each cinema with a follower once, and no unfollowed ones" do
    follow(cinemas(:odeon_hull)) # as Sam already does
    assert_equal [ cinemas(:odeon_hull) ], Cinema.followed.to_a
  end

  test "listings_url is limited to 2000 characters" do
    cinema = cinemas(:odeon_hull)
    cinema.listings_url = "https://example.test/#{"a" * 1900}"
    assert cinema.valid?
    cinema.listings_url = "https://example.test/#{"a" * 2000}"
    assert_not cinema.valid?
  end

  test "due_for_refresh lists followed cinemas never scraped" do
    assert_includes Cinema.due_for_refresh, cinemas(:odeon_hull)
  end

  test "due_for_refresh uses the cinema's own chain interval" do
    freeze_time do
      slow, fast = cinemas(:odeon_hull, :vue_hull)
      follow(fast)
      slow.chain.update!(refresh_interval_hours: 48)
      fast.chain.update!(refresh_interval_hours: 24)
      [ slow, fast ].each { |cinema| cinema.update!(last_scraped_at: 30.hours.ago) }
      assert_equal [ fast ], Cinema.due_for_refresh.to_a
    end
  end

  test "due_for_refresh is not due exactly at the interval" do
    freeze_time do
      cinema = cinemas(:odeon_hull)
      cinema.update!(last_scraped_at: 24.hours.ago)
      assert_not_includes Cinema.due_for_refresh, cinema
      cinema.update!(last_scraped_at: 24.hours.ago - 1.second)
      assert_includes Cinema.due_for_refresh, cinema
    end
  end

  test "due_for_refresh skips unfollowed cinemas" do
    assert_not_includes Cinema.due_for_refresh, cinemas(:vue_hull)
  end

  test "due_for_refresh skips inactive cinemas, inactive chains and cinemas with no site_slug" do
    inactive, no_slug, off_chain = cinemas(:odeon_hull, :vue_hull, :curzon_soho)
    [ no_slug, off_chain ].each { |cinema| follow(cinema) }
    assert_equal [ inactive, no_slug, off_chain ].to_set, Cinema.due_for_refresh.to_set

    inactive.update!(active: false)
    no_slug.update!(site_slug: nil)
    off_chain.chain.update!(active: false)
    assert_empty Cinema.due_for_refresh
  end

  test "due_for_refresh lists a cinema once when two users follow it" do
    follow(cinemas(:odeon_hull)) # as Sam already does
    assert_equal [ cinemas(:odeon_hull) ], Cinema.due_for_refresh.to_a
  end

  test "scrapable is active cinemas with a slug on an active chain" do
    assert_equal [ cinemas(:vue_leeds) ], left_after_exclusions.scrapable.to_a
  end

  test "stale when never scraped or attempted" do
    assert_includes Cinema.stale_for_refresh, cinemas(:odeon_hull)
  end

  test "not stale when scraped 30 minutes ago" do
    freeze_time do
      cinemas(:odeon_hull).update!(last_scraped_at: 30.minutes.ago)
      assert_not_includes Cinema.stale_for_refresh, cinemas(:odeon_hull)
    end
  end

  test "not stale when attempted 30 minutes ago" do
    freeze_time do
      cinemas(:odeon_hull).update!(refresh_attempted_at: 30.minutes.ago)
      assert_not_includes Cinema.stale_for_refresh, cinemas(:odeon_hull)
    end
  end

  test "stale when both are 90 minutes old" do
    freeze_time do
      cinemas(:odeon_hull).update!(last_scraped_at: 90.minutes.ago, refresh_attempted_at: 90.minutes.ago)
      assert_includes Cinema.stale_for_refresh, cinemas(:odeon_hull)
    end
  end

  test "stale_for_refresh uses each chain's own window" do
    freeze_time do
      chains(:odeon).update!(refresh_window_minutes: 120)
      chains(:vue).update!(refresh_window_minutes: 60)
      long, short = cinemas(:odeon_hull, :vue_hull)
      [ long, short ].each { |cinema| cinema.update!(last_scraped_at: 90.minutes.ago) }
      assert_includes Cinema.stale_for_refresh, short
      assert_not_includes Cinema.stale_for_refresh, long
    end
  end

  test "inactive or slugless cinemas are never stale" do
    assert_equal [ cinemas(:vue_leeds) ], left_after_exclusions.stale_for_refresh.to_a
  end

  test "stale? matches stale_for_refresh" do
    freeze_time do
      cinema = cinemas(:odeon_hull)
      [
        [ nil, nil, true ],
        [ 30.minutes.ago, nil, false ],
        [ nil, 30.minutes.ago, false ],
        [ 90.minutes.ago, 90.minutes.ago, true ]
      ].each do |scraped, attempted, stale|
        cinema.update!(last_scraped_at: scraped, refresh_attempted_at: attempted)
        assert_equal [ stale, stale ], [ Cinema.stale_for_refresh.include?(cinema), cinema.stale? ], [ scraped, attempted ].inspect
      end
    end
  end

  test "refresh queues a stale cinema and stamps it" do
    cinema = cinemas(:odeon_hull)
    assert_enqueued_jobs 1, only: Showings::RefreshCinemaJob, queue: "within_5_seconds" do
      assert cinema.refresh
    end
    assert_not_nil cinema.reload.refresh_attempted_at
  end

  test "refresh skips a fresh cinema" do
    cinema = cinemas(:odeon_hull)
    cinema.update!(last_scraped_at: 1.minute.ago)
    assert_no_enqueued_jobs { assert_not cinema.refresh }
  end

  test "refresh takes a queue" do
    cinema = cinemas(:odeon_hull)
    assert_enqueued_jobs 1, only: Showings::RefreshCinemaJob, queue: "within_5_minutes" do
      cinema.refresh(queue: "within_5_minutes")
    end
  end

  test "force queues without stamping" do
    attempted = 1.minute.ago.change(usec: 0)
    cinema = cinemas(:odeon_hull)
    cinema.update!(refresh_attempted_at: attempted)
    assert_enqueued_with(job: Showings::RefreshCinemaJob, args: [ cinema, { force: true } ], queue: "within_1_hour") do
      assert cinema.refresh(queue: "within_1_hour", force: true)
    end
    assert_equal attempted, cinema.reload.refresh_attempted_at
  end

  test "refresh_now imports just this cinema" do
    cinema = cinemas(:odeon_hull)
    calls = []
    original = Showings::Importer.method(:call)
    Showings::Importer.define_singleton_method(:call) { |**kwargs| calls << kwargs; :run }
    begin
      assert_equal :run, cinema.refresh_now
    ensure
      Showings::Importer.define_singleton_method(:call, original)
    end
    assert_equal [ { chain: cinema.chain, cinemas: [ cinema ] } ], calls
  end

  test "scraped_within_window? is true when scraped 30 minutes ago" do
    freeze_time do
      cinemas(:odeon_hull).update!(last_scraped_at: 30.minutes.ago)
      assert cinemas(:odeon_hull).scraped_within_window?
    end
  end

  test "scraped_within_window? is false when scraped 90 minutes ago" do
    freeze_time do
      cinemas(:odeon_hull).update!(last_scraped_at: 90.minutes.ago)
      assert_not cinemas(:odeon_hull).scraped_within_window?
    end
  end

  test "scraped_within_window? is false when never scraped" do
    assert_not cinemas(:odeon_hull).scraped_within_window?
  end

  test "scraped_within_window? ignores refresh_attempted_at" do
    freeze_time do
      cinemas(:odeon_hull).update!(refresh_attempted_at: 1.minute.ago)
      assert_not cinemas(:odeon_hull).scraped_within_window?
    end
  end

  test "next_showing is this cinema's earliest upcoming showing, premium or not" do
    cinema, other_cinema = cinemas(:vue_hull, :vue_leeds)
    release, other_release = release_of(films(:alien)), release_of(films(:hamlet))
    Showing.create!(release: release, cinema: cinema, starts_at: 1.hour.ago)
    Showing.create!(release: release, cinema: cinema, starts_at: 1.hour.from_now, withdrawn_at: Time.current)
    Showing.create!(release: release, cinema: other_cinema, starts_at: 1.hour.from_now)
    other_film = Showing.create!(release: other_release, cinema: cinema, starts_at: 1.day.from_now, premium_screen: true)
    ordinary = Showing.create!(release: release, cinema: cinema, starts_at: 2.days.from_now)
    premium = Showing.create!(release: release, cinema: cinema, starts_at: 3.days.from_now, premium_screen: true)

    assert_equal ordinary, cinema.next_showing(release.film)
    assert_equal premium, cinema.next_showing(release.film, premium: true)
    assert_equal other_film, cinema.next_showing
  end

  test "next_showing is nil when there is none" do
    assert_nil cinemas(:vue_hull).next_showing
  end

  test "next_premium_showing is this cinema's earliest premium showing of the film" do
    cinema, other_cinema = cinemas(:vue_hull, :vue_leeds)
    release, other_release = release_of(films(:alien)), release_of(films(:hamlet))
    Showing.create!(release: release, cinema: cinema, starts_at: 1.day.from_now)
    Showing.create!(release: release, cinema: other_cinema, starts_at: 1.day.from_now, premium_screen: true)
    other_film = Showing.create!(release: other_release, cinema: cinema, starts_at: 2.days.from_now, premium_screen: true)
    expected = Showing.create!(release: release, cinema: cinema, starts_at: 3.days.from_now, premium_screen: true)
    Showing.create!(release: release, cinema: cinema, starts_at: 4.days.from_now, premium_screen: true)

    assert_equal expected, cinema.next_premium_showing(release.film)
    assert_equal other_film, cinema.next_premium_showing
  end

  test "next_premium_showing is nil when there is none" do
    showing = showings(:vertigo_at_odeon_hull)
    Showing.create!(cinema: showing.cinema, release: showing.release, starts_at: 1.hour.ago, premium_screen: true)

    assert_nil showing.cinema.next_premium_showing(films(:vertigo))
  end

  private

  def follow(cinema) = UserCinema.create!(user: users(:jo), cinema: cinema)

  def release_of(film) = film.releases.create!(kind: "wide", starts_on: Date.new(2026, 6, 1))

  # Four cinemas: one inactive, one with no slug, one on an inactive chain, and Vue Leeds.
  def left_after_exclusions
    cinemas(:odeon_hull).update!(active: false)
    cinemas(:vue_hull).update!(site_slug: nil)
    chains(:curzon).update!(active: false)
    Cinema.where(id: cinemas(:odeon_hull, :vue_hull, :curzon_soho, :vue_leeds))
  end
end
