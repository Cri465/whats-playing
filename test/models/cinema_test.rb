require "test_helper"

class CinemaTest < ActiveSupport::TestCase
  test "requires a chain and a name" do
    cinema = Cinema.new

    assert_not cinema.valid?
    assert_includes cinema.errors.attribute_names, :chain
    assert_includes cinema.errors.attribute_names, :name
  end

  test "site_slug is unique per chain but reusable across chains" do
    picturehouse = create_chain(slug: "picturehouse")
    curzon = create_chain(slug: "curzon")
    create_cinema(chain: picturehouse, site_slug: "soho")

    cross_chain = Cinema.new(chain: curzon, name: "Curzon Soho", site_slug: "soho")
    assert cross_chain.valid?

    same_chain = Cinema.new(chain: picturehouse, name: "Other", site_slug: "soho")
    assert_not same_chain.valid?
    assert_includes same_chain.errors.attribute_names, :site_slug
  end

  test "site_slug may be blank for a venue with no scraper mapping" do
    cinema = Cinema.new(chain: create_chain, name: "Discovered Venue", site_slug: nil)

    assert cinema.valid?
  end

  test "two venues with no site_slug can coexist in one chain" do
    chain = create_chain
    create_cinema(chain: chain, name: "One", site_slug: nil)
    second = Cinema.new(chain: chain, name: "Two", site_slug: nil)

    assert second.valid?
    assert second.save
  end

  test "latitude and longitude must be within valid ranges" do
    cinema = Cinema.new(chain: create_chain, name: "Nowhere",
                        latitude: 91.0, longitude: 181.0)

    assert_not cinema.valid?
    assert_includes cinema.errors.attribute_names, :latitude
    assert_includes cinema.errors.attribute_names, :longitude
  end

  test "geocoded scope excludes venues missing coordinates" do
    placed = create_cinema(site_slug: "placed")
    create_cinema(site_slug: "unplaced", latitude: nil, longitude: nil)

    assert_equal [ placed ], Cinema.geocoded.to_a
  end

  test "coordinates returns a pair, or nil when ungeocoded" do
    assert_equal [ 51.4613, -0.1156 ], create_cinema.coordinates
    assert_nil create_cinema(site_slug: "x", latitude: nil, longitude: nil).coordinates
  end

  test "followed scope returns only cinemas someone follows" do
    followed = create_cinema(site_slug: "followed")
    create_cinema(site_slug: "ignored")
    create_user_cinema(cinema: followed)

    assert_equal [ followed ], Cinema.followed.to_a
  end

  test "followed scope excludes muted follows" do
    cinema = create_cinema(site_slug: "muted")
    create_user_cinema(cinema: cinema, muted: true)

    assert_empty Cinema.followed.to_a
  end

  test "followed scope returns a cinema once even with several followers" do
    cinema = create_cinema(site_slug: "popular")
    3.times { create_user_cinema(cinema: cinema) }

    assert_equal [ cinema ], Cinema.followed.to_a
  end

  test "a never-scraped followed cinema is due for refresh" do
    cinema = create_cinema(site_slug: "fresh", last_scraped_at: nil)
    create_user_cinema(cinema: cinema)

    assert_includes Cinema.due_for_refresh, cinema
  end

  test "a cinema scraped inside its chain's interval is not due" do
    chain = create_chain(refresh_interval_hours: 24)
    cinema = create_cinema(chain: chain, last_scraped_at: 2.hours.ago)
    create_user_cinema(cinema: cinema)

    assert_empty Cinema.due_for_refresh.to_a
  end

  test "a cinema scraped longer ago than its chain's interval is due" do
    chain = create_chain(refresh_interval_hours: 6)
    cinema = create_cinema(chain: chain, last_scraped_at: 7.hours.ago)
    create_user_cinema(cinema: cinema)

    assert_includes Cinema.due_for_refresh, cinema
  end

  test "each chain's own interval is honoured" do
    hourly = create_chain(slug: "hourly", refresh_interval_hours: 1)
    daily = create_chain(slug: "daily", refresh_interval_hours: 24)
    due = create_cinema(chain: hourly, last_scraped_at: 3.hours.ago)
    not_due = create_cinema(chain: daily, last_scraped_at: 3.hours.ago)
    create_user_cinema(cinema: due)
    create_user_cinema(cinema: not_due)

    assert_equal [ due ], Cinema.due_for_refresh.to_a
  end

  test "an unfollowed cinema is never due, however stale" do
    create_cinema(site_slug: "lonely", last_scraped_at: 10.years.ago)

    assert_empty Cinema.due_for_refresh.to_a
  end

  test "an inactive cinema is never due" do
    cinema = create_cinema(site_slug: "closed", active: false, last_scraped_at: nil)
    create_user_cinema(cinema: cinema)

    assert_empty Cinema.due_for_refresh.to_a
  end

  test "a cinema on an inactive chain is never due" do
    chain = create_chain(slug: "gone", active: false)
    cinema = create_cinema(chain: chain, last_scraped_at: nil)
    create_user_cinema(cinema: cinema)

    assert_empty Cinema.due_for_refresh.to_a
  end

  test "a cinema with no site_slug cannot be scraped and is never due" do
    # Phase 3 will discover venues through Google Places before a scraper maps
    # them. That is a legitimate state, not an error.
    cinema = create_cinema(site_slug: nil, last_scraped_at: nil)
    create_user_cinema(cinema: cinema)

    assert_empty Cinema.due_for_refresh.to_a
  end
end
