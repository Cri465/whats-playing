require "test_helper"

class SeedsTest < ActiveSupport::TestCase
  SEEDS = Rails.root.join("db/seeds.rb")

  def with_env(name)
    original = Rails.env
    Rails.env = name
    yield
  ensure
    Rails.env = original
  end

  test "loading twice gives the same records, quietly" do
    assert_silent do
      2.times { load SEEDS }
    end
    assert_equal 3, Chain.count
    assert_equal 9, Cinema.count
    assert_equal 6, Film.count
    assert_equal 2, User.count
    assert_equal 9, UserCinema.count
  end

  test "the demo user is at The Ritzy and follows every sample cinema" do
    load SEEDS
    user = User.find_by!(email: "you@example.test")
    assert user.valid_password?("password123")
    assert_equal 10, user.search_radius_miles
    assert_equal "SW2 1JG", user.home_postcode
    ritzy = Cinema.find_by!(site_slug: "the-ritzy")
    assert_equal [ ritzy.latitude, ritzy.longitude ], [ user.home_latitude, user.home_longitude ]
    assert_equal 8, user.cinemas.count
    assert_equal Cinema.where.not(site_slug: "440").pluck(:id).sort, user.cinemas.pluck(:id).sort
  end

  test "the demo user is an admin, even when it already existed, and the Hull user is not" do
    load SEEDS
    User.find_by!(email: "you@example.test").update!(admin: false)
    assert_silent { load SEEDS }
    assert User.find_by!(email: "you@example.test").admin?
    assert_not User.find_by!(email: "hull@example.test").admin?
  end

  test "ODEON Hull is seeded under the ODEON chain" do
    load SEEDS
    chain = Chain.find_by!(slug: Odeon::CinemaSync::CHAIN[:slug])
    assert_equal [ "ODEON", "odeon", "https://www.odeon.co.uk" ], [ chain.name, chain.scraper_key, chain.base_url ]
    hull = chain.cinemas.find_by!(site_slug: "440")
    assert_equal [ "ODEON Hull", "Kingston Park, Kingston Street, Hull", "https://www.odeon.co.uk/cinemas/hull/" ],
                 [ hull.name, hull.address, hull.listings_url ]
    assert_equal [ BigDecimal("53.737"), BigDecimal("-0.3447") ], [ hull.latitude, hull.longitude ]
  end

  test "an existing ODEON Hull without a listings url gets it filled, other values stay" do
    load SEEDS
    hull = Cinema.find_by!(site_slug: "440")
    hull.update!(listings_url: nil, name: "ODEON Hull (refined)")
    assert_silent { load SEEDS }
    assert_equal "https://www.odeon.co.uk/cinemas/hull/", hull.reload.listings_url
    assert_equal "ODEON Hull (refined)", hull.name
  end

  test "the Hull user is at ODEON Hull and follows only it" do
    load SEEDS
    hull = Cinema.find_by!(site_slug: "440")
    user = User.find_by!(email: "hull@example.test")
    assert user.valid_password?("password123")
    assert_equal 10, user.search_radius_miles
    assert_nil user.home_postcode
    assert_equal [ hull.latitude, hull.longitude ], [ user.home_latitude, user.home_longitude ]
    assert_equal [ hull.id ], user.cinemas.pluck(:id)
  end

  test "cinemas, chains and films have their details" do
    load SEEDS
    assert_equal %w[https://www.curzon.com https://www.odeon.co.uk https://www.picturehouses.com], Chain.order(:slug).pluck(:base_url)
    assert_equal %w[fixture odeon], Chain.distinct.order(:scraper_key).pluck(:scraper_key)
    soho = Cinema.find_by!(site_slug: "soho")
    assert_equal [ "Curzon Soho", "W1D 5DY" ], [ soho.name, soho.postcode ]
    assert_equal [ BigDecimal("51.5129"), BigDecimal("-0.1316") ], [ soho.latitude, soho.longitude ]
    dune = Film.find_by!(title: "Dune: Part Two")
    assert_equal [ 2024, 166, "12A" ], [ dune.year, dune.runtime_minutes, dune.certificate ]
  end

  test "sample cinemas get their listings url from the fixture scraper" do
    load SEEDS
    assert_equal "https://www.curzon.com/cinema/soho/whats-on", Cinema.find_by!(site_slug: "soho").listings_url
    assert_equal 9, Cinema.where.not(listings_url: nil).count
  end

  test "an existing sample cinema without a listings url gets it filled" do
    load SEEDS
    Cinema.update_all(listings_url: nil)
    assert_silent { load SEEDS }
    assert_equal "https://www.curzon.com/cinema/soho/whats-on", Cinema.find_by!(site_slug: "soho").listings_url
  end

  test "no demo user is created in production" do
    with_env("production") { load SEEDS }
    assert_equal 0, User.count
    assert_equal 0, UserCinema.count
    assert_equal 9, Cinema.count
    assert_equal "test", Rails.env
  end
end
