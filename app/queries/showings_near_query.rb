# Live showings at geocoded cinemas within a radius of a point. This is the
# only place the distance SQL is used.
class ShowingsNearQuery
  attr_reader :radius, :days, :kinds

  def initialize(latitude:, longitude:, radius: 10, from: Date.current, days: 7, kinds: nil, user: nil, film: nil, premium: false)
    @latitude = latitude
    @longitude = longitude
    @radius = whole_number(radius, default: 10, range: 1..500)
    @from = from
    @user = user
    @film = film
    @premium = premium
    @days = whole_number(days, default: 7, range: 1..90)
    @kinds = Array(kinds).map(&:to_s).select { |kind| Release::KINDS.include?(kind) }.presence
  end

  # Each showing carries #distance_miles. The select adds a computed column, so
  # #count is taken without it (a count over "showings.*, expr" is invalid SQL),
  # and film and cinema are preloaded because `includes` can drop that column.
  def results
    @results ||= Showing.live
      .joins(cinema: :chain)
      .merge(Cinema.geocoded.active)
      .merge(Chain.active)
      .then { |scope| @user ? scope.where.not(muted_by_user.arel.exists) : scope }
      .where(starts_at: window)
      .then { |scope| kinds ? scope.joins(:release).where(releases: { kind: kinds }) : scope }
      .then { |scope| @film ? scope.of_film(@film) : scope }
      .then { |scope| @premium ? scope.premium : scope }
      .where(Arel.sql(distance_sql).lteq(radius))
      .select("showings.*", "#{distance_sql} AS distance_miles")
      .order(:starts_at, Arel.sql(distance_sql))
      .preload(:cinema, release: :film)
      .extending(CountWithoutComputedColumns)
  end

  def by_day
    results.group_by { |showing| showing.starts_at.in_time_zone.to_date }
  end

  module CountWithoutComputedColumns
    def count(*args)
      args.empty? ? unscope(:select, :order).count(:all) : super
    end
  end

  private

  def muted_by_user
    UserCinema.where(user_id: @user.id, muted: true).where("user_cinemas.cinema_id = cinemas.id")
  end

  # Anything that isn't a finite number falls back to the default; the rest is
  # truncated to a whole number and kept within the range.
  def whole_number(value, default:, range:)
    number = Float(value)
    return default unless number.finite?

    number.to_i.clamp(range)
  rescue ArgumentError, TypeError
    default
  end

  # Whole London days, the first day included.
  def window
    @from.in_time_zone...(@from + @days).in_time_zone
  end

  def distance_sql
    @distance_sql ||= Geo::Haversine.distance_sql(latitude: @latitude, longitude: @longitude)
  end
end
