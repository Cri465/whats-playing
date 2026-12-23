require "test_helper"

class Places::ImportTest < ActiveSupport::TestCase
  include EmptyDatabase

  AREAS = "GB.ENG.H3\tCity and Borough of Leeds\tLeeds\t1\nGB.ENG.G5\tKent\tKent\t2\n"
  NATIONS = "GB.ENG\tEngland\tEngland\t1\nGB.NIR\tNorthern Ireland\tNorthern Ireland\t2\n"

  # GeoNames' 19 columns, tab separated.
  def line(id:, name:, names: "", latitude: "53.79648", longitude: "-1.54785", kind: "P", code: "PPL", nation: "ENG", area: "H3", population: "0")
    [ id, name, name, names, latitude, longitude, kind, code, "GB", "", nation, area, "", "", population, "", "", "Europe/London", "2026-01-01" ].join("\t")
  end

  def import(*lines)
    Places::Import.call(files: Places::Download::Files.new(places: lines.map { |text| "#{text}\n" }.join, areas: AREAS, nations: NATIONS))
  end

  test "creates places with their names, area, nation, population and position" do
    result = import(line(id: 2644688, name: "Leeds", names: "LBA,Lids,\u041B\u0438\u0434\u0441", population: "536280"))

    place = Place.sole
    assert_equal [ 1, 0 ], [ result.imported, result.removed ]
    assert_equal [ 2644688, "Leeds", "leeds", "City and Borough of Leeds", "England", 536280 ],
                 [ place.geonames_id, place.name, place.normalized_name, place.area, place.nation, place.population ]
    assert_equal %w[leeds lba lids] + [ "\u043B\u0438\u0434\u0441" ], place.names
    assert_equal [ BigDecimal("53.79648"), BigDecimal("-1.54785") ], [ place.latitude, place.longitude ]
    assert place.valid?
  end

  test "an unknown area is left blank" do
    import(line(id: 1, name: "Belfast", nation: "NIR", area: "N09000003"))
    assert_equal [ nil, "Northern Ireland", "Belfast, Northern Ireland" ], Place.sole.then { |place| [ place.area, place.nation, place.label ] }
  end

  test "leaves out what isn't a place, and historical, abandoned and destroyed ones" do
    import(line(id: 1, name: "Leeds"), line(id: 2, name: "Leeds Castle", kind: "S", code: "CSTL"),
           *%w[PPLH PPLCH PPLQ PPLW].each_with_index.map { |code, i| line(id: 10 + i, name: "Gone", code: code) })
    assert_equal [ 1 ], Place.pluck(:geonames_id)
  end

  test "importing again updates places and removes the ones no longer listed" do
    import(line(id: 1, name: "Leeds"), line(id: 2, name: "York"))
    leeds = Place.find_by!(geonames_id: 1)

    result = import(line(id: 1, name: "Leeds City", population: "5"), line(id: 3, name: "Hull"))

    assert_equal [ 2, 1 ], [ result.imported, result.removed ]
    assert_equal [ 1, 3 ], Place.order(:geonames_id).pluck(:geonames_id)
    assert_equal [ leeds.id, "Leeds City", [ "leeds city" ], 5 ], Place.find_by!(geonames_id: 1).then { |place| [ place.id, place.name, place.names, place.population ] }
  end

  test "empty area or nation names change nothing" do
    import(line(id: 9, name: "York"))
    listing = "#{line(id: 1, name: "Leeds")}\n"
    [ { areas: "", nations: NATIONS }, { areas: AREAS, nations: "" } ].each do |names|
      assert_raises(Places::Import::NoPlaces) { Places::Import.call(files: Places::Download::Files.new(places: listing, **names)) }
    end
    assert_equal [ "York" ], Place.pluck(:name)
  end

  test "a file with no places, or a broken line, changes nothing" do
    import(line(id: 9, name: "York"))
    assert_raises(Places::Import::NoPlaces) { import }
    assert_raises(Places::Import::NoPlaces) { import(line(id: 2, name: "Castle", kind: "S")) }
    assert_raises(StandardError) { import(line(id: 1, name: "Leeds"), line(id: 2, name: "York", latitude: "")) }
    assert_equal [ "York" ], Place.pluck(:name)
  end
end
