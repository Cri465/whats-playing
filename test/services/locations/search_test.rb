require "test_helper"

class Locations::SearchTest < ActiveSupport::TestCase
  def labels(text)
    found = Locations::Search.call(text)
    [ found.best&.label, found.others.map(&:label) ]
  end

  test "an exact name wins over a larger place that only starts that way" do
    Place.create!(geonames_id: 1, name: "Leedstown", area: "Cornwall", nation: "England", population: 1_000_000, latitude: 50.17, longitude: -5.36)
    assert_equal [ "Leeds, England", [ "Leeds, Kent" ] ], labels("leeds")
    other = Locations::Search.call("leeds").others.sole
    assert_equal [ BigDecimal("51.24677"), BigDecimal("0.60682") ], [ other.latitude, other.longitude ]
  end

  test "with no exact name, several matches are all offered and none is picked" do
    Place.create!(geonames_id: 1, name: "Leedstown", area: "Cornwall", nation: "England", population: 1_000_000, latitude: 50.17, longitude: -5.36)
    assert_equal [ nil, [ "Leedstown, Cornwall", "Leeds, England", "Leeds, Kent" ] ], labels("leed")
  end

  test "with no exact name, any word of a name can match, as in the suggestions" do
    Place.create!(geonames_id: 1, name: "Hulme", area: "Manchester", nation: "England", population: 8_932, latitude: 53.46, longitude: -2.25)
    assert_equal [ nil, [ "Kingston upon Hull, England", "Hulme, Manchester" ] ], labels("hul")
  end

  test "with no exact name, a single match is the best" do
    Place.create!(geonames_id: 1, name: "Birmingham", area: "West Midlands", nation: "England", latitude: 52.48, longitude: -1.9)
    assert_equal [ "Birmingham, West Midlands", [] ], labels("birmingam")
  end

  test "a postcode is looked up, and gives nothing when it doesn't exist" do
    stub_request(:get, "https://api.postcodes.io/postcodes/HU12PQ")
      .to_return(body: { result: { postcode: "HU1 2PQ", latitude: 53.7, longitude: -0.3 } }.to_json, headers: { "Content-Type" => "application/json" })
    assert_equal [ "HU1 2PQ", [] ], labels("hu1 2pq")
    stub_request(:get, "https://api.postcodes.io/postcodes/ZZ999ZZ").to_return(status: 404)
    assert_equal [ nil, [] ], labels("ZZ99 9ZZ")
  end

  test "blank text gives nothing" do
    [ nil, "", " " ].each { |text| assert_equal [ nil, [] ], labels(text) }
  end
end
