require "test_helper"

class SeedsTest < ActiveSupport::TestCase
  include EmptyDatabase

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
    assert_equal 5, Chain.count
    assert_equal 5, Cinema.count
    assert_equal 0, Film.count
    assert_equal 1, User.count
    assert_equal 5, UserCinema.count
    assert_equal 7, Place.count
  end

  test "a few real places can be searched for without the import" do
    load SEEDS
    assert_equal [ "Batley, Kirklees", "Belfast, Northern Ireland", "Kingston upon Hull, England", "Leeds, England", "Leeds, Kent", "London, England", "York, England" ],
                 Place.all.map(&:label).sort
    assert_includes Place.find_by!(name: "Kingston upon Hull").names, "hull"
  end

  test "places already imported are left alone" do
    Place.create!(geonames_id: 2644688, name: "Leeds", nation: "England", population: 1, latitude: 53.8, longitude: -1.5)
    load SEEDS
    assert_equal 1, Place.find_by!(geonames_id: 2644688).population
  end

  test "the demo user follows the five cinemas near Hull" do
    load SEEDS
    user = User.find_by!(email: "you@example.test")
    assert user.valid_password?("password123")
    assert_equal %w[10065 40 440 X06JK X06TJ], user.cinemas.pluck(:site_slug).sort
  end

  test "the demo user is an admin, even when it already existed" do
    load SEEDS
    User.find_by!(email: "you@example.test").update!(admin: false)
    assert_silent { load SEEDS }
    assert User.find_by!(email: "you@example.test").admin?
  end

  test "ODEON Hull is seeded under the ODEON chain" do
    load SEEDS
    chain = Chain.find_by!(slug: "odeon")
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

  test "the chains read through gems and their Hull-area cinemas are seeded" do
    load SEEDS
    assert_equal %w[odeon vue cineworld everyman showcase], Chain.where(slug: ChainGems.all.map(&:slug)).order(:id).pluck(:scraper_key)

    vue = Cinema.find_by!(chain: Chain.find_by!(slug: "vue"), site_slug: "10065")
    assert_equal [ "Vue Hull", "Princes Quay Shopping Centre, Princess Quay, Hull, HU1 2PQ", "https://www.myvue.com/cinema/hull-princes-quay" ],
                 [ vue.name, vue.address, vue.listings_url ]
    assert_equal [ BigDecimal("53.74226"), BigDecimal("-0.33942") ], [ vue.latitude, vue.longitude ]

    cineworld = Cinema.find_by!(chain: Chain.find_by!(slug: "cineworld"), site_slug: "40")
    assert_equal [ "Cineworld Hull", "http://www.cineworld.co.uk/cinemas/40/information" ], [ cineworld.name, cineworld.listings_url ]
    assert_equal [ "Everyman York", "https://www.everymancinema.com/theaters/x06tj-everyman-york" ],
                 Cinema.find_by!(site_slug: "X06TJ").then { |cinema| [ cinema.name, cinema.listings_url ] }
    showcase = Cinema.find_by!(site_slug: "X06JK")
    assert_equal [ "Showcase Leeds", "Gelderd Road, Batley, WF17 9TB", BigDecimal("53.7441"), BigDecimal("-1.6401") ],
                 [ showcase.name, showcase.address, showcase.latitude, showcase.longitude ]
    assert_equal "https://www.showcasecinemas.co.uk/theaters/x06jk-showcase-cinema-de-lux-leeds", showcase.listings_url
  end

  test "chains have their site addresses" do
    load SEEDS
    assert_equal %w[https://www.cineworld.co.uk https://www.everymancinema.com https://www.odeon.co.uk
                    https://www.showcasecinemas.co.uk https://www.myvue.com],
                 Chain.order(:slug).pluck(:base_url)
  end

  test "production gets the real chains and cinemas, and no demo user or made-up records" do
    with_env("production") { load SEEDS }
    assert_equal 0, User.count
    assert_equal 0, UserCinema.count
    assert_equal %w[cineworld everyman odeon showcase vue], Chain.order(:slug).pluck(:scraper_key)
    assert_equal %w[10065 40 440 X06JK X06TJ], Cinema.pluck(:site_slug).sort
    assert_equal 0, Film.count
    assert_equal "test", Rails.env
  end
end
