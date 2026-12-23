module Postcodes
  class Client
    BASE_URL = "https://api.postcodes.io".freeze

    def initialize
      @connection = Faraday.new(url: BASE_URL) do |f|
        f.response :json
        f.options.open_timeout = 5
        f.options.timeout = 5
      end
    end

    # The Location of a postcode, or of the middle of the area its first half
    # covers. nil when there is none.
    def find(text)
      postcode = Postcodes.tidy(text)
      full = postcode.match?(FULL)
      result = get(full ? "postcodes/#{postcode.delete(" ")}" : "outcodes/#{postcode}")
      return unless result && result["latitude"] && result["longitude"]

      Location.new(label: result.fetch(full ? "postcode" : "outcode"), latitude: result["latitude"], longitude: result["longitude"])
    end

    private

    def get(path)
      response = @connection.get(path)
      return if response.status == 404
      raise Error, "postcodes.io responded #{response.status}" unless response.success?

      result = response.body["result"] if response.body.is_a?(Hash)
      result || raise(Error, "Unexpected postcodes.io response")
    rescue Faraday::Error => e
      raise Error, "#{e.class}: #{e.message}"
    end
  end
end
