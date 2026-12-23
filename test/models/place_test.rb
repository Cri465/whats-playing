require "test_helper"

class PlaceTest < ActiveSupport::TestCase
  include EmptyDatabase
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

  def found(text, **options) = Place.search(text, **options).map(&:label)

  test "search finds a place by any of its names, however it is typed" do
    create_place(name: "Kingston upon Hull", names: [ "Hull" ], area: "City of Kingston upon Hull")
    create_place(name: "Cardiff", names: [ "Caerdydd" ], nation: "Wales")
    create_place(name: "King's Lynn", area: "Norfolk")
    [ "Hull", " HULL ", "kingston-upon-hull" ].each { |text| assert_equal [ "Kingston upon Hull, England" ], found(text), text }
    assert_equal [ "Cardiff, Wales" ], found("Caerdydd")
    assert_equal [ "King's Lynn, Norfolk" ], found("kings lynn")
  end

  test "search puts exact names first, then longer ones, each largest first" do
    create_place(name: "Leedstown", area: "Cornwall", population: 1_000_000)
    create_place(name: "Leeds", area: "Kent", population: 700)
    create_place(name: "Leeds", area: "City and Borough of Leeds", population: 536_280)
    create_place(name: "Leeds Village", area: "Kent", population: 5)
    create_place(name: "New Leeds", area: "Aberdeenshire")
    assert_equal [ "Leeds, England", "Leeds, Kent", "Leedstown, Cornwall", "Leeds Village, Kent" ], found("leeds")
    assert_equal [ "Leeds, England", "Leeds, Kent", "Leedstown, Cornwall" ], found("leeds", limit: 3)
  end

  test "search gives at most 10" do
    12.times { |i| create_place(name: "Newport", area: "Area #{i}") }
    assert_equal 10, found("newport").size
  end

  test "search tries close spellings only when nothing else matches, largest first" do
    create_place(name: "Birmingham", area: "West Midlands", population: 1_144_919)
    create_place(name: "Birling", area: "Kent")
    assert_equal [ "Birmingham, West Midlands" ], found("Birmingam")

    create_place(name: "Birmingam", area: "Exactly")
    assert_equal [ "Birmingam, Exactly" ], found("Birmingam")
    assert_empty found("Zzyzx")
  end

  test "search copes with blank, odd and very long text" do
    create_place
    [ nil, "", "  ", "%", "_____", "\0", "'" ].each { |text| assert_empty found(text), text.inspect }
    assert_empty found("x" * 100_000)
  end
end
