require "test_helper"

class PlaceTest < ActiveSupport::TestCase
  test "normalize_name ignores case, accents and punctuation" do
    { "Stoke-on-Trent" => "stoke on trent", "King's Lynn" => "kings lynn", "King\u2019s Lynn" => "kings lynn",
      "Ynys M\u00F4n" => "ynys mon", "  St. Albans " => "st albans", "100%_\0" => "100", nil => "" }.each do |text, expected|
      assert_equal expected, Place.normalize_name(text), text.inspect
    end
  end

  test "keeps its searchable names, its own included, once each" do
    place = add_place("Newcastle upon Tyne", names: [ "Newcastle", "Newcastle-upon-Tyne", "NEWCASTLE", "" ])
    assert_equal "newcastle upon tyne", place.normalized_name
    assert_equal [ "newcastle upon tyne", "newcastle" ], place.names
  end

  test "the label is the name and area" do
    assert_equal "Leeds, Kent", places(:leeds_kent).label
  end

  test "the label uses the nation when the area is missing or only repeats the name" do
    assert_equal "Leeds, England", places(:leeds).label
    assert_equal "Newport, Wales", add_place("Newport", area: "Newport", nation: "Wales").label
    assert_equal "Sark, England", add_place("Sark", area: nil).label
    assert_equal "Ely, Elyshire", add_place("Ely", area: "Elyshire").label
  end

  test "a geonames id is used once, by validation and by index" do
    copy = places(:leeds).dup
    assert_not copy.valid?
    assert_raises(ActiveRecord::RecordNotUnique) { copy.save!(validate: false) }
  end

  test "name, nation and coordinates are required and checked" do
    place = Place.new
    assert_not place.valid?
    %i[geonames_id name nation latitude longitude].each { |field| assert place.errors.include?(field), field.to_s }
    assert_not places(:leeds).tap { |saved| saved.latitude = 91 }.valid?
    assert_not places(:leeds).tap { |saved| saved.longitude = -181 }.valid?
  end

  def exactly(text, **options) = Place.exactly_named(text, **options).map(&:label)

  def loosely(text, **options) = Place.loosely_named(text, **options).map(&:label)

  test "an exact search finds a place by any of its names, however it is typed" do
    add_place("Cardiff", names: [ "Caerdydd" ], nation: "Wales")
    add_place("King's Lynn", area: "Norfolk")
    [ "Hull", " HULL ", "kingston-upon-hull" ].each { |text| assert_equal [ "Kingston upon Hull, England" ], exactly(text), text }
    assert_equal [ "Cardiff, Wales" ], exactly("Caerdydd")
    assert_equal [ "King's Lynn, Norfolk" ], exactly("kings lynn")
  end

  test "exact and loose searches put the largest first" do
    places(:leeds_kent).update!(population: 600_000) # more than the other Leeds, which has the lower id
    add_place("Leedstown", area: "Cornwall", population: 1_000_000)
    add_place("Leeds Village", area: "Kent", population: 5)
    add_place("New Leeds", area: "Aberdeenshire")
    assert_equal [ "Leeds, Kent", "Leeds, England" ], exactly("leeds")
    assert_equal [ "Leeds, Kent" ], exactly("leeds", limit: 1)
    assert_equal [ "Leedstown, Cornwall", "Leeds, Kent", "Leeds, England", "Leeds Village, Kent", "New Leeds, Aberdeenshire" ], loosely("leeds")
    assert_equal [ "Leedstown, Cornwall", "Leeds, Kent", "Leeds, England" ], loosely("leeds", limit: 3)
  end

  test "exact and loose searches give at most 10" do
    12.times { |i| add_place("Newport", area: "Area #{i}") }
    assert_equal 10, exactly("newport").size
    assert_equal 10, loosely("newport").size
  end

  test "a loose search tries close spellings only when no name starts that way" do
    add_place("Birmingham", area: "West Midlands", population: 1_144_919)
    add_place("Birling", area: "Kent")
    assert_equal [ "Birmingham, West Midlands" ], loosely("Birmingam")
    assert_empty exactly("Birmingam")

    add_place("Birmingam", area: "Exactly")
    assert_equal [ "Birmingam, Exactly" ], loosely("Birmingam")
    assert_equal [ "Birmingam, Exactly" ], exactly("Birmingam")
    assert_empty loosely("Zzyzx")
  end

  test "exact and loose searches cope with blank, odd and very long text" do
    [ nil, "", "  ", "%", "_____", "\0", "'", "x" * 100_000 ].each do |text|
      assert_empty exactly(text), text.to_s.first(20).inspect
      assert_empty loosely(text), text.to_s.first(20).inspect
    end
  end

  def suggested(text) = Place.suggest(text).map(&:label)

  test "suggest finds a place by the start of any word in its name" do
    [ "hu", "hul", "hull", "kingston", "Kingston-upon" ].each { |text| assert_equal [ "Kingston upon Hull, England" ], suggested(text), text }
    assert_empty suggested("ull")
  end

  test "suggest finds another name only when it is typed in full" do
    add_place("Cardiff", names: [ "Caerdydd" ], nation: "Wales")
    assert_equal [ "Cardiff, Wales" ], suggested("caerdydd")
    assert_empty suggested("caer")
  end

  test "suggest puts the largest first, even above exact names, and tries no close spellings" do
    add_place("Leedstown", area: "Cornwall", population: 1_000_000)
    assert_equal [ "Leedstown, Cornwall", "Leeds, England", "Leeds, Kent" ], suggested("leeds")
    assert_empty suggested("leads")
  end

  test "suggest gives at most 10" do
    12.times { |i| add_place("Newport", area: "Area #{i}") }
    assert_equal 10, suggested("newport").size
  end

  test "suggest needs two characters, and copes with odd and very long text" do
    add_place("H")
    [ nil, "", "h", " h. ", "%", "__", "\0", "x" * 100_000 ].each { |text| assert_empty suggested(text), text.to_s.first(20).inspect }
  end

  private

  def add_place(name, **attrs)
    @geonames_id = (@geonames_id || 0) + 1
    Place.create!({ geonames_id: @geonames_id, name: name, nation: "England", latitude: 53.8, longitude: -1.5 }.merge(attrs))
  end
end
