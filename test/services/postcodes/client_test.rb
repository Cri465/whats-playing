require "test_helper"

class Postcodes::ClientTest < ActiveSupport::TestCase
  API = "https://api.postcodes.io"

  def find(text) = Postcodes::Client.new.find(text)

  def stub(path, status: 200, body: nil, **result)
    stub_request(:get, "#{API}/#{path}").to_return(status: status, body: body || { status: status, result: result.presence }.to_json,
                                                   headers: { "Content-Type" => "application/json" })
  end

  test "a full postcode is found in any case and spacing" do
    stub("postcodes/HU12PQ", postcode: "HU1 2PQ", latitude: 53.742572, longitude: -0.339365)
    [ "HU1 2PQ", "hu12pq", "  Hu1  2pQ " ].each do |text|
      assert_equal Location.new(label: "HU1 2PQ", latitude: 53.742572, longitude: -0.339365), find(text), text
    end
  end

  test "the first half of a postcode gives the middle of its area" do
    stub("outcodes/HU1", outcode: "HU1", latitude: 53.7428, longitude: -0.3379)
    assert_equal Location.new(label: "HU1", latitude: 53.7428, longitude: -0.3379), find("hu1")
  end

  test "one that doesn't exist, or has no position, is nil" do
    stub("postcodes/ZZ999ZZ", status: 404)
    assert_nil find("ZZ99 9ZZ")
    stub("postcodes/JE24WD", postcode: "JE2 4WD", latitude: nil, longitude: nil)
    assert_nil find("JE2 4WD")
  end

  test "any other answer, or none, raises Error" do
    stub("postcodes/HU12PQ", status: 500)
    assert_raises(Postcodes::Error) { find("HU1 2PQ") }
    [ "<html>Down</html>", "[]", "{}" ].each do |body|
      stub("postcodes/HU12PQ", body: body)
      assert_raises(Postcodes::Error, body) { find("HU1 2PQ") }
    end
    stub_request(:get, "#{API}/postcodes/HU12PQ").to_timeout
    assert_raises(Postcodes::Error) { find("HU1 2PQ") }
  end

  test "knows what looks like a postcode" do
    [ "HU1 2PQ", "hu12pq", "SW1A 1AA", "m1 1ae", "HU1", "SW1A", "e1" ].each { |text| assert Postcodes.postcode?(text), text }
    [ "Hull", "", nil, "HU", "HU1 2", "HU1 2PQ/../x", "HU1\nLeeds", "123" ].each { |text| assert_not Postcodes.postcode?(text), text.inspect }
  end
end
