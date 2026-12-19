module Geo
  module Haversine
    EARTH_RADIUS_MILES = 3959.0

    def self.distance_miles(lat1, lon1, lat2, lon2)
      dlat = (lat2 - lat1) * Math::PI / 180
      dlon = (lon2 - lon1) * Math::PI / 180
      a = Math.sin(dlat / 2)**2 +
          Math.cos(lat1 * Math::PI / 180) * Math.cos(lat2 * Math::PI / 180) * Math.sin(dlon / 2)**2
      2 * EARTH_RADIUS_MILES * Math.asin([ 1.0, Math.sqrt(a) ].min)
    end
  end
end
