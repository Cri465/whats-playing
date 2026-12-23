require "test_helper"

class Locations::SearchTest < ActiveSupport::TestCase
  include EmptyDatabase
  test "a place name gives the matching places as locations" do
    create_place(name: "Leeds", area: "Kent", latitude: 51.24677, longitude: 0.60682)
    create_place(name: "Leeds", population: 536_280)
    locations = Locations::Search.call("leeds")
    assert_equal [ "Leeds, England", "Leeds, Kent" ], locations.map(&:label)
    assert_equal [ BigDecimal("51.24677"), BigDecimal("0.60682") ], [ locations.last.latitude, locations.last.longitude ]
  end

  test "a postcode is looked up, and gives nothing when it doesn't exist" do
    stub_request(:get, "https://api.postcodes.io/postcodes/HU12PQ")
      .to_return(body: { result: { postcode: "HU1 2PQ", latitude: 53.7, longitude: -0.3 } }.to_json, headers: { "Content-Type" => "application/json" })
    assert_equal [ "HU1 2PQ" ], Locations::Search.call("hu1 2pq").map(&:label)
    stub_request(:get, "https://api.postcodes.io/postcodes/ZZ999ZZ").to_return(status: 404)
    assert_empty Locations::Search.call("ZZ99 9ZZ")
  end

  test "blank text gives nothing" do
    [ nil, "", " " ].each { |text| assert_empty Locations::Search.call(text) }
  end
end
