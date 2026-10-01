module Geo
  # Great-circle distance in statute miles. Deliberately not PostGIS: UK
  # cinemas number in the hundreds, so a scalar expression over an
  # unindexed table is fast enough and keeps deployment portable.
  module Haversine
    EARTH_RADIUS_MILES = 3959.0

    class << self
      def distance_miles(lat1, lon1, lat2, lon2)
        rlat1, rlon1, rlat2, rlon2 = [ lat1, lon1, lat2, lon2 ].map { |d| to_radians(Float(d)) }

        dlat = rlat2 - rlat1
        dlon = rlon2 - rlon1

        a = (Math.sin(dlat / 2)**2) +
            (Math.cos(rlat1) * Math.cos(rlat2) * (Math.sin(dlon / 2)**2))

        EARTH_RADIUS_MILES * 2 * Math.asin(Math.sqrt(a))
      end

      # Returns a SQL scalar expression in miles between the given point and
      # each row of +table+. Coordinates are cast through Float() so the
      # result is never a vector for injection.
      def distance_sql(latitude:, longitude:, table: "cinemas")
        lat = Float(latitude)
        lon = Float(longitude)
        rad = Math::PI / 180

        <<~SQL.squish
          (#{EARTH_RADIUS_MILES} * 2 * ASIN(SQRT(
            POWER(SIN(((#{table}.latitude - #{lat}) * #{rad}) / 2), 2) +
            COS(#{table}.latitude * #{rad}) * COS(#{lat} * #{rad}) *
            POWER(SIN(((#{table}.longitude - #{lon}) * #{rad}) / 2), 2)
          )))
        SQL
      end

      private

      def to_radians(degrees)
        degrees * Math::PI / 180
      end
    end
  end
end
