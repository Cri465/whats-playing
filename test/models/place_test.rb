require "test_helper"

class PlaceTest < ActiveSupport::TestCase
  test "normalize_name ignores case, accents and punctuation" do
    { "Stoke-on-Trent" => "stoke on trent", "King's Lynn" => "kings lynn", "King\u2019s Lynn" => "kings lynn",
      "Ynys M\u00F4n" => "ynys mon", "  St. Albans " => "st albans", "100%_\0" => "100", nil => "" }.each do |text, expected|
      assert_equal expected, Place.normalize_name(text), text.inspect
    end
  end

  test "keeps its searchable names, its own included, once each" do
    place = create_place(name: "Kingston upon Hull", names: [ "Hull", "Kingston-upon-Hull", "HULL", "" ])
    assert_equal "kingston upon hull", place.normalized_name
    assert_equal [ "kingston upon hull", "hull" ], place.names
  end

  test "the label is the name and area" do
    assert_equal "Leeds, Kent", create_place(area: "Kent").label
  end

  test "the label uses the nation when the area is missing or only repeats the name" do
    assert_equal "Leeds, England", create_place(area: "City and Borough of Leeds").label
    assert_equal "Newport, Wales", create_place(name: "Newport", area: "Newport", nation: "Wales").label
    assert_equal "Sark, England", create_place(name: "Sark", area: nil).label
    assert_equal "Ely, Elyshire", create_place(name: "Ely", area: "Elyshire").label
  end

  test "a geonames id is used once, by validation and by index" do
    place = create_place
    copy = place.dup
    assert_not copy.valid?
    assert_raises(ActiveRecord::RecordNotUnique) { copy.save!(validate: false) }
  end

  test "name, nation and coordinates are required and checked" do
    place = Place.new
    assert_not place.valid?
    %i[geonames_id name nation latitude longitude].each { |field| assert place.errors.include?(field), field.to_s }
    assert_not create_place.tap { |saved| saved.latitude = 91 }.valid?
    assert_not create_place.tap { |saved| saved.longitude = -181 }.valid?
  end
end
