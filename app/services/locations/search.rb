module Locations
  # The places in the UK someone may mean: a town, city, village, district or
  # postcode. Raises Postcodes::Error when a postcode can't be looked up.
  class Search
    def self.call(text)
      return [ Postcodes::Client.new.find(text) ].compact if Postcodes.postcode?(text)

      Place.search(text).map { |place| Location.new(label: place.label, latitude: place.latitude, longitude: place.longitude) }
    end
  end
end
