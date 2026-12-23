# The cinemas we can fetch listings for within a radius of a point, nearest first.
# This is the only place the distance SQL is used.
class NearbyCinemasQuery
  DEFAULT_RADIUS = 10

  attr_reader :radius

  # Whole miles from what someone asked for.
  def self.radius(value) = WholeNumber.parse(value, default: DEFAULT_RADIUS, range: 1..500)

  # Raises ArgumentError for a latitude or longitude that can't exist.
  def initialize(latitude:, longitude:, radius: nil)
    @latitude = coordinate(latitude, limit: 90)
    @longitude = coordinate(longitude, limit: 180)
    @radius = self.class.radius(radius)
  end

  # Each cinema carries #distance_miles.
  def results
    @results ||= Cinema.scrapable.geocoded
      .where(distance.lteq(radius))
      .select(Cinema.arel_table[Arel.star], distance.as("distance_miles"))
      .order(distance, :name, :id)
      .preload(:chain)
  end

  private

  def coordinate(value, limit:)
    number = Float(value)
    raise ArgumentError, "#{value.inspect} is not between -#{limit} and #{limit}" unless number.between?(-limit, limit)

    number
  rescue TypeError
    raise ArgumentError, "#{value.inspect} is not a coordinate"
  end

  def distance
    @distance ||= Arel.sql(Geo::Haversine.distance_sql(latitude: @latitude, longitude: @longitude))
  end
end
