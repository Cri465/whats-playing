require "test_helper"

class CinemaTest < ActiveSupport::TestCase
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
end
