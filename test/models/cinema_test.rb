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
end
