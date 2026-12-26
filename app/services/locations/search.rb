module Locations
  # The places in the UK someone may mean: a town, city, village, district or
  # postcode. Raises Postcodes::Error when a postcode can't be looked up.
  class Search
    def self.call(text)
      return Found.new(best: Postcodes::Client.new.find(text), others: []) if Postcodes.postcode?(text)

      places = Place.exactly_named(text)
      exact = places.any?
      places = Place.loosely_named(text) unless exact
      locations = places.map { |place| Location.of(place) }
      # Several loose matches are all guesses, so none is picked.
      return Found.new(best: nil, others: locations) if !exact && locations.many?

      Found.new(best: locations.first, others: locations.drop(1))
    end
  end
end
