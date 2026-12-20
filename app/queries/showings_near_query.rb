# Live showings at geocoded cinemas within a radius of a point. This is the
# only place the distance SQL is used.
class ShowingsNearQuery
  attr_reader :radius, :days

  def initialize(latitude:, longitude:, radius: 10, from: Date.current, days: 7)
    @latitude = latitude
    @longitude = longitude
    @radius = radius
    @from = from
    @days = days
  end

  # Each showing carries #distance_miles. The select adds a computed column, so
  # #count is taken without it (a count over "showings.*, expr" is invalid SQL),
  # and film and cinema are preloaded because `includes` can drop that column.
  def results
    @results ||= Showing.live
      .joins(:cinema)
      .merge(Cinema.geocoded)
      .where(starts_at: window)
      .where("#{distance_sql} <= ?", radius)
      .select("showings.*", "#{distance_sql} AS distance_miles")
      .order(:starts_at, Arel.sql(distance_sql))
      .preload(:cinema, release: :film)
      .extending(CountWithoutComputedColumns)
  end

  module CountWithoutComputedColumns
    def count(*args)
      args.empty? ? unscope(:select, :order).count(:all) : super
    end
  end

  private

  # Whole London days, the first day included.
  def window
    @from.in_time_zone...(@from + @days).in_time_zone
  end

  def distance_sql
    @distance_sql ||= Geo::Haversine.distance_sql(latitude: @latitude, longitude: @longitude)
  end
end
