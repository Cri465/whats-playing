module Places
  # Fetches GeoNames' list of UK features, and the names of its areas and nations.
  class Download
    class Error < StandardError; end

    Files = Data.define(:places, :areas, :nations)

    BASE_URL = "https://download.geonames.org/export/dump/".freeze

    def self.call = new.call

    def initialize
      @connection = Faraday.new(url: BASE_URL) do |f|
        f.response :raise_error
        f.options.open_timeout = 10
        f.options.timeout = 60
      end
    end

    def call
      Files.new(places: unzip(get("GB.zip"), "GB.txt"), areas: text(get("admin2Codes.txt")), nations: text(get("admin1CodesASCII.txt")))
    end

    private

    def get(file)
      @connection.get(file).body
    rescue Faraday::Error => e
      raise Error, "#{file}: #{e.message}"
    end

    def unzip(archive, name)
      entry = Zip::File.open_buffer(StringIO.new(archive)).find_entry(name)
      raise Error, "#{name} is missing from the archive" unless entry

      text(entry.get_input_stream.read)
    rescue Zip::Error => e
      raise Error, "#{name}: #{e.message}"
    end

    def text(bytes) = bytes.dup.force_encoding(Encoding::UTF_8)
  end
end
