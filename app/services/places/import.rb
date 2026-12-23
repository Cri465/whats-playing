module Places
  # Makes the places match GeoNames' UK list: creates, updates and removes by
  # GeoNames id, all or nothing.
  class Import
    class NoPlaces < StandardError; end

    Result = Data.define(:imported, :removed)

    WRITE_SIZE = 1_000
    # Historical (the last a historical capital), abandoned and destroyed places.
    GONE = %w[PPLH PPLCH PPLQ PPLW].freeze

    def self.call(files: Download.call) = new(files).call

    def initialize(files)
      @files = files
      @areas = names_by_code(files.areas)
      @nations = names_by_code(files.nations)
    end

    def call
      rows = @files.places.each_line(chomp: true).filter_map { |line| place(line.split("\t", -1)) }
      raise NoPlaces, "GeoNames listed no places, areas or nations" if [ rows, @areas, @nations ].any?(&:empty?)

      Place.transaction do
        rows.each_slice(WRITE_SIZE) { |slice| Place.upsert_all(slice, unique_by: :geonames_id) }
        removed = Place.where.not(geonames_id: rows.pluck(:geonames_id)).delete_all
        Result.new(imported: rows.size, removed: removed)
      end
    end

    private

    # "GB.ENG.G5<tab>Kent<tab>..." and "GB.ENG<tab>England<tab>..."
    def names_by_code(text)
      text.each_line(chomp: true).to_h { |line| line.split("\t").first(2) }
    end

    # Columns are listed in the readme at https://download.geonames.org/export/dump/
    def place(columns)
      id, name, _, other_names, latitude, longitude, feature_class, feature_code, country, _, nation, area = columns
      return if feature_class != "P" || GONE.include?(feature_code)

      names = Place.searchable_names(name, other_names.split(","))
      { geonames_id: id, name: name, normalized_name: names.first, names: names,
        area: @areas["#{country}.#{nation}.#{area}"], nation: @nations.fetch("#{country}.#{nation}", "United Kingdom"),
        population: columns[14], latitude: latitude, longitude: longitude }
    end
  end
end
