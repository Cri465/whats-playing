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

    # Builds the same calculation as distance_miles for PostgreSQL, measured
    # from the given point to `table`.latitude/longitude. The point is checked
    # to be numeric so it is safe to interpolate. LEAST caps the square root's
    # input at 1 because rounding can push identical points just past it.
    def self.distance_sql(latitude:, longitude:, table: "cinemas")
      lat = Float(latitude)
      lon = Float(longitude)
      raise ArgumentError, "coordinates must be finite" unless lat.finite? && lon.finite?
      raise ArgumentError, "invalid table name: #{table.inspect}" unless table.to_s.match?(/\A[a-z_][a-z0-9_]*\z/)

      <<~SQL.squish
        2 * #{EARTH_RADIUS_MILES} * asin(LEAST(1, sqrt(
          power(sin(radians(#{table}.latitude - #{lat}) / 2), 2) +
          cos(radians(#{lat})) * cos(radians(#{table}.latitude)) *
          power(sin(radians(#{table}.longitude - #{lon}) / 2), 2)
        )))
      SQL
    end
  end
end
