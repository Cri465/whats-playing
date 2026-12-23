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
    existing = create_cinema(site_slug: "ritzy")
    cinema = Cinema.new(chain: existing.chain, name: "Other", site_slug: "ritzy")
    assert_not cinema.valid?
    assert_includes cinema.errors[:site_slug], "has already been taken"
  end

  test "the database also rejects the same site_slug within a chain" do
    existing = create_cinema(site_slug: "ritzy")
    cinema = Cinema.new(chain: existing.chain, name: "Other", site_slug: "ritzy")
    assert_raises(ActiveRecord::RecordNotUnique) { cinema.save!(validate: false) }
  end

  test "the same site_slug is fine across chains" do
    create_cinema(site_slug: "ritzy")
    assert Cinema.new(chain: create_chain, name: "Other", site_slug: "ritzy").valid?
  end

  test "two cinemas in a chain can both have no site_slug" do
    chain = create_chain
    create_cinema(chain: chain, site_slug: nil)
    assert_nothing_raised { create_cinema(chain: chain, site_slug: nil) }
  end

  test "a blank site_slug is saved as null" do
    chain = create_chain
    create_cinema(chain: chain, site_slug: "")
    cinema = create_cinema(chain: chain, site_slug: "  ")
    assert_nil cinema.reload.site_slug
    assert_equal 2, chain.cinemas.where(site_slug: nil).count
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
    assert create_cinema(latitude: nil, longitude: nil).persisted?
  end

  test "geocoded needs both coordinates" do
    both = create_cinema(latitude: 51.4613, longitude: -0.1156)
    create_cinema(latitude: 51.4613)
    create_cinema(longitude: -0.1156)
    create_cinema
    assert_equal [ both ], Cinema.geocoded.to_a
  end

  test "active returns only active cinemas" do
    active = create_cinema
    create_cinema(active: false)
    assert_equal [ active ], Cinema.active.to_a
  end

  test "deleting a chain deletes its cinemas" do
    chain = create_chain
    create_cinema(chain: chain)
    assert_difference -> { Cinema.count }, -1 do
      chain.destroy
    end
  end

  test "the database deletes cinemas when a chain is deleted without callbacks" do
    chain = create_chain
    create_cinema(chain: chain)
    assert_difference -> { Cinema.count }, -1 do
      chain.delete
    end
  end

  test "followed includes cinemas with an unmuted follower and excludes unfollowed and muted-only ones" do
    followed = create_followed_cinema
    mixed = create_followed_cinema(muted: true)
    UserCinema.create!(user: create_user, cinema: mixed)
    muted_only = create_followed_cinema(muted: true)
    unfollowed = create_cinema(site_slug: "unfollowed")
    assert_equal [ followed, mixed ].sort_by(&:id), Cinema.followed.to_a.sort_by(&:id)
    assert_empty [ muted_only, unfollowed ] & Cinema.followed.to_a
  end

  test "listings_url is limited to 2000 characters" do
    cinema = create_cinema
    cinema.listings_url = "https://example.test/#{"a" * 1900}"
    assert cinema.valid?
    cinema.listings_url = "https://example.test/#{"a" * 2000}"
    assert_not cinema.valid?
  end

  test "due_for_refresh lists followed cinemas never scraped" do
    cinema = create_followed_cinema
    assert_includes Cinema.due_for_refresh, cinema
  end

  test "due_for_refresh uses the cinema's own chain interval" do
    freeze_time do
      slow = create_followed_cinema(chain: create_chain(refresh_interval_hours: 48), last_scraped_at: 30.hours.ago)
      fast = create_followed_cinema(chain: create_chain(refresh_interval_hours: 24), last_scraped_at: 30.hours.ago)
      assert_equal [ fast ], Cinema.due_for_refresh.to_a
      assert_not_includes Cinema.due_for_refresh, slow
    end
  end

  test "due_for_refresh is not due exactly at the interval" do
    freeze_time do
      cinema = create_followed_cinema(last_scraped_at: 24.hours.ago)
      assert_not_includes Cinema.due_for_refresh, cinema
      cinema.update!(last_scraped_at: 24.hours.ago - 1.second)
      assert_includes Cinema.due_for_refresh, cinema
    end
  end

  test "due_for_refresh skips unfollowed cinemas" do
    assert_not_includes Cinema.due_for_refresh, create_cinema(site_slug: "a")
  end

  test "due_for_refresh skips cinemas only muted followers follow" do
    cinema = create_followed_cinema(muted: true)
    assert_not_includes Cinema.due_for_refresh, cinema
  end

  test "due_for_refresh includes a cinema one follower has muted and another hasn't" do
    cinema = create_followed_cinema(muted: true)
    UserCinema.create!(user: create_user, cinema: cinema)
    assert_includes Cinema.due_for_refresh, cinema
  end

  test "due_for_refresh skips inactive cinemas, inactive chains and cinemas with no site_slug" do
    inactive = create_followed_cinema(active: false)
    off_chain = create_followed_cinema(chain: create_chain(active: false))
    no_slug = create_followed_cinema(site_slug: nil)
    due = Cinema.due_for_refresh
    assert_empty [ inactive, off_chain, no_slug ] & due.to_a
  end

  test "due_for_refresh lists a cinema once when two users follow it" do
    cinema = create_followed_cinema
    UserCinema.create!(user: create_user, cinema: cinema)
    assert_equal [ cinema ], Cinema.due_for_refresh.to_a
  end

  test "scrapable is active cinemas with a slug on an active chain" do
    included = create_cinema(site_slug: "a")
    inactive = create_cinema(site_slug: "b", active: false)
    slugless = create_cinema(site_slug: nil)
    off_chain = create_cinema(chain: create_chain(active: false), site_slug: "c")
    assert_includes Cinema.scrapable, included
    assert_empty [ inactive, slugless, off_chain ] & Cinema.scrapable.to_a
  end

  test "stale when never scraped or attempted" do
    cinema = create_cinema(site_slug: "a")
    assert_includes Cinema.stale_for_refresh, cinema
  end

  test "not stale when scraped 30 minutes ago" do
    freeze_time do
      cinema = create_cinema(site_slug: "a", last_scraped_at: 30.minutes.ago)
      assert_not_includes Cinema.stale_for_refresh, cinema
    end
  end

  test "not stale when attempted 30 minutes ago" do
    freeze_time do
      cinema = create_cinema(site_slug: "a", refresh_attempted_at: 30.minutes.ago)
      assert_not_includes Cinema.stale_for_refresh, cinema
    end
  end

  test "stale when both are 90 minutes old" do
    freeze_time do
      cinema = create_cinema(site_slug: "a", last_scraped_at: 90.minutes.ago, refresh_attempted_at: 90.minutes.ago)
      assert_includes Cinema.stale_for_refresh, cinema
    end
  end

  test "stale_for_refresh uses each chain's own window" do
    freeze_time do
      long = create_cinema(chain: create_chain(refresh_window_minutes: 120), site_slug: "a", last_scraped_at: 90.minutes.ago)
      short = create_cinema(chain: create_chain(refresh_window_minutes: 60), site_slug: "b", last_scraped_at: 90.minutes.ago)
      assert_equal [ short ], Cinema.stale_for_refresh.to_a
      assert_not_includes Cinema.stale_for_refresh, long
    end
  end

  test "inactive or slugless cinemas are never stale" do
    inactive = create_cinema(site_slug: "a", active: false)
    slugless = create_cinema(site_slug: nil)
    off_chain = create_cinema(chain: create_chain(active: false), site_slug: "b")
    assert_empty [ inactive, slugless, off_chain ] & Cinema.stale_for_refresh.to_a
  end

  test "stale? matches stale_for_refresh" do
    freeze_time do
      [
        {},
        { last_scraped_at: 30.minutes.ago },
        { refresh_attempted_at: 30.minutes.ago },
        { last_scraped_at: 90.minutes.ago, refresh_attempted_at: 90.minutes.ago }
      ].each_with_index do |attrs, i|
        cinema = create_cinema(site_slug: "stale-#{i}", **attrs)
        assert_equal Cinema.stale_for_refresh.include?(cinema), cinema.stale?, attrs.inspect
      end
    end
  end

  test "refresh queues a stale cinema and stamps it" do
    cinema = create_cinema(site_slug: "a")
    assert_enqueued_jobs 1, only: Showings::RefreshCinemaJob, queue: "within_5_seconds" do
      assert cinema.refresh
    end
    assert_not_nil cinema.reload.refresh_attempted_at
  end

  test "refresh skips a fresh cinema" do
    cinema = create_cinema(site_slug: "a", last_scraped_at: 1.minute.ago)
    assert_no_enqueued_jobs { assert_not cinema.refresh }
  end

  test "refresh takes a queue" do
    cinema = create_cinema(site_slug: "a")
    assert_enqueued_jobs 1, only: Showings::RefreshCinemaJob, queue: "within_5_minutes" do
      cinema.refresh(queue: "within_5_minutes")
    end
  end

  test "force queues without stamping" do
    attempted = 1.minute.ago.change(usec: 0)
    cinema = create_cinema(site_slug: "a", refresh_attempted_at: attempted)
    assert_enqueued_with(job: Showings::RefreshCinemaJob, args: [ cinema, { force: true } ], queue: "within_1_hour") do
      assert cinema.refresh(queue: "within_1_hour", force: true)
    end
    assert_equal attempted, cinema.reload.refresh_attempted_at
  end

  test "refresh_now imports just this cinema" do
    cinema = create_cinema(site_slug: "a")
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
    freeze_time { assert create_cinema(last_scraped_at: 30.minutes.ago).scraped_within_window? }
  end

  test "scraped_within_window? is false when scraped 90 minutes ago" do
    freeze_time { assert_not create_cinema(last_scraped_at: 90.minutes.ago).scraped_within_window? }
  end

  test "scraped_within_window? is false when never scraped" do
    assert_not create_cinema.scraped_within_window?
  end

  test "scraped_within_window? ignores refresh_attempted_at" do
    freeze_time { assert_not create_cinema(refresh_attempted_at: 1.minute.ago).scraped_within_window? }
  end

  test "next_showing is this cinema's earliest upcoming showing, premium or not" do
    cinema = create_cinema
    release = create_release(film: create_film(title: "Dune"))
    other_release = create_release(film: create_film(title: "Heat"))
    create_showing(release: release, cinema: cinema, starts_at: 1.hour.ago)
    create_showing(release: release, cinema: cinema, starts_at: 1.hour.from_now, withdrawn_at: Time.current)
    create_showing(release: release, cinema: create_cinema, starts_at: 1.hour.from_now)
    other_film = create_showing(release: other_release, cinema: cinema, starts_at: 1.day.from_now, premium_screen: true)
    ordinary = create_showing(release: release, cinema: cinema, starts_at: 2.days.from_now)
    premium = create_showing(release: release, cinema: cinema, starts_at: 3.days.from_now, premium_screen: true)

    assert_equal ordinary, cinema.next_showing(release.film)
    assert_equal premium, cinema.next_showing(release.film, premium: true)
    assert_equal other_film, cinema.next_showing
  end

  test "next_showing is nil when there is none" do
    assert_nil create_cinema.next_showing
  end

  test "next_premium_showing is this cinema's earliest premium showing of the film" do
    cinema = create_cinema
    release = create_release(film: create_film(title: "Dune"))
    other_release = create_release(film: create_film(title: "Heat"))
    create_showing(release: release, cinema: cinema, starts_at: 1.day.from_now)
    create_showing(release: release, cinema: create_cinema, starts_at: 1.day.from_now, premium_screen: true)
    other_film = create_showing(release: other_release, cinema: cinema, starts_at: 2.days.from_now, premium_screen: true)
    expected = create_showing(release: release, cinema: cinema, starts_at: 3.days.from_now, premium_screen: true)
    create_showing(release: release, cinema: cinema, starts_at: 4.days.from_now, premium_screen: true)

    assert_equal expected, cinema.next_premium_showing(release.film)
    assert_equal other_film, cinema.next_premium_showing
  end

  test "next_premium_showing is nil when there is none" do
    cinema = create_cinema
    showing = create_showing(cinema: cinema)
    create_showing(cinema: cinema, release: showing.release, starts_at: 1.hour.ago, premium_screen: true)

    assert_nil cinema.next_premium_showing(showing.release.film)
  end

  private

  def create_followed_cinema(muted: false, **attrs)
    cinema = create_cinema(**{ site_slug: "slug-#{next_builder_number}" }.merge(attrs))
    UserCinema.create!(user: create_user, cinema: cinema, muted: muted)
    cinema
  end
end
