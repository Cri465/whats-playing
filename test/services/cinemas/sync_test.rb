require "test_helper"

class Cinemas::SyncTest < ActiveSupport::TestCase
  FakeCinema = Struct.new(:id, :name, :adr, :latitude, :longitude, :url, keyword_init: true)

  class FakeSource
    def initialize(cinemas) = @cinemas = cinemas
    def all = @cinemas
  end

  class BrokenSource
    def all = raise("ODEON is down")
  end

  # The chains being synced start out unknown, unless a test syncs them first.
  setup { chains(:odeon, :vue).each(&:destroy!) }

  def hull(**overrides)
    FakeCinema.new(id: "440", name: "Hull",
                   adr: { street_address: "Kingston Park", extended_address: "Kingston Street", locality: "Hull" },
                   latitude: 53.74, longitude: -0.33, url: "https://www.odeon.co.uk/cinemas/hull/", **overrides)
  end

  def leicester_square
    FakeCinema.new(id: "120", name: "Leicester Square",
                   adr: { street_address: "24 Leicester Square", extended_address: " ", locality: "London" },
                   latitude: nil, longitude: nil, url: "https://www.odeon.co.uk/cinemas/leicester-square/")
  end

  def sync(*cinemas, token: -> { })
    Cinemas::Sync.call(odeon, source: FakeSource.new(cinemas), token: token)
  end

  def odeon = ChainGems.fetch("odeon")

  test "creates the chain and cinemas with ODEON's names, address and coordinates" do
    result = sync(hull, leicester_square)

    assert_equal Cinemas::Sync::Result.new(created: 2, updated: 0, deactivated: 0), result
    chain = Chain.find_by!(slug: "odeon")
    assert_equal [ "ODEON", "odeon", "https://www.odeon.co.uk" ], [ chain.name, chain.scraper_key, chain.base_url ]
    cinema = chain.cinemas.find_by!(site_slug: "440")
    assert_equal "ODEON Hull", cinema.name
    assert_equal "Kingston Park, Kingston Street, Hull", cinema.address
    assert_equal [ 53.74, -0.33 ], [ cinema.latitude.to_f, cinema.longitude.to_f ]
    assert_equal "https://www.odeon.co.uk/cinemas/hull/", cinema.listings_url
    assert_nil cinema.postcode
    assert cinema.active
    other = chain.cinemas.find_by!(site_slug: "120")
    assert_equal "ODEON Leicester Square", other.name
    assert_equal "24 Leicester Square, London", other.address
    assert_nil other.latitude
  end

  test "running twice changes nothing and counts updates" do
    sync(hull, leicester_square)
    assert_no_difference -> { Cinema.count } do
      assert_equal Cinemas::Sync::Result.new(created: 0, updated: 2, deactivated: 0), sync(hull, leicester_square)
    end
    assert_equal 1, Chain.where(slug: "odeon").count
  end

  test "a cinema missing from the list is deactivated, not deleted, keeping its showings and followers" do
    sync(hull, leicester_square)
    cinema = Cinema.find_by!(site_slug: "120")
    UserCinema.create!(user: users(:jo), cinema: cinema)
    Showing.create!(release: releases(:vertigo_rerelease), cinema: cinema, starts_at: 1.day.from_now)

    assert_equal Cinemas::Sync::Result.new(created: 0, updated: 1, deactivated: 1), sync(hull)
    cinema.reload
    assert_not cinema.active
    assert_equal 1, cinema.showings.count
    assert_equal 1, cinema.user_cinemas.count
    assert_equal 0, sync(hull).deactivated
  end

  test "a deactivated cinema that reappears is active again" do
    sync(hull, leicester_square)
    sync(leicester_square)
    assert_not Cinema.find_by!(site_slug: "440").active
    sync(hull)
    assert Cinema.find_by!(site_slug: "440").active
  end

  test "other chains' cinemas are untouched" do
    soho = cinemas(:curzon_soho)
    soho.update!(site_slug: "440")
    sync(hull, leicester_square)
    sync(leicester_square)
    assert soho.reload.active
    assert_equal "Curzon Soho", soho.name
  end

  test "names Vue cinemas by full name" do
    vue = FakeCinema.new(id: "10065", name: "Hull", adr: { street_address: "Princes Quay", locality: "Hull" },
                         latitude: 53.74, longitude: -0.33, url: "https://www.myvue.com/cinema/hull-princes-quay")
    vue.define_singleton_method(:full_name) { "Vue Hull" }

    Cinemas::Sync.call(ChainGems.fetch("vue"), source: FakeSource.new([ vue ]), token: -> { })

    chain = Chain.find_by!(slug: "vue")
    assert_equal [ "Vue", "vue", "https://www.myvue.com" ], [ chain.name, chain.scraper_key, chain.base_url ]
    assert_equal "Vue Hull", chain.cinemas.find_by!(site_slug: "10065").name
  end

  test "stores integer ids as strings" do
    cineworld = FakeCinema.new(id: 40, name: "Hull", adr: { locality: "Hull" }, latitude: 53.79, longitude: -0.35, url: "http://www.cineworld.co.uk/cinemas/40/information")
    cineworld.define_singleton_method(:full_name) { "Cineworld Hull" }

    Cinemas::Sync.call(ChainGems.fetch("cineworld"), source: FakeSource.new([ cineworld ]), token: -> { })

    assert_equal "Cineworld Hull", Chain.find_by!(slug: "cineworld").cinemas.find_by!(site_slug: "40").name
  end

  test "the token is ensured once before listing" do
    calls = []
    source = Object.new
    listed = [ hull ]
    source.define_singleton_method(:all) { calls << :all; listed }
    Cinemas::Sync.call(odeon, source: source, token: -> { calls << :token })
    assert_equal [ :token, :all ], calls
  end

  test "a source error raises and changes nothing" do
    sync(hull)
    assert_no_changes -> { [ Chain.count, Cinema.count, Cinema.pluck(:active, :updated_at) ] } do
      assert_raises(RuntimeError) { Cinemas::Sync.call(odeon, source: BrokenSource.new, token: -> { }) }
    end
    assert Cinema.find_by!(site_slug: "440").active
  end

  test "a failure while writing rolls back the chain and every cinema" do
    broken = hull(id: "441", latitude: 999)
    assert_no_difference [ "Chain.count", "Cinema.count" ] do
      assert_raises(ActiveRecord::RecordInvalid) do
        Cinemas::Sync.call(odeon, source: FakeSource.new([ hull, broken ]), token: -> { })
      end
    end
  end

  test "an empty list raises and leaves the chain's cinemas active" do
    sync(hull)

    error = assert_raises(Cinemas::Sync::EmptyList) { sync }

    assert_equal "ODEON returned no cinemas", error.message
    assert Chain.find_by!(slug: "odeon").cinemas.all?(&:active)
  end
end
