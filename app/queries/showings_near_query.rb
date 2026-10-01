# Every question worth asking of this application starts from geography:
# "what is on near me this week." This is the only consumer of Haversine SQL,
# so radius logic has exactly one home.
class ShowingsNearQuery
  MAX_RADIUS_MILES = 500
  MAX_DAYS = 90

  attr_reader :latitude, :longitude, :radius_miles, :from, :days, :kinds

  def initialize(latitude:, longitude:, radius_miles: 10, from: Date.current, days: 7, kind: nil)
    @latitude = Float(latitude)
    @longitude = Float(longitude)
    @radius_miles = clamp(radius_miles, 1, MAX_RADIUS_MILES, default: 10)
    @from = from.to_date
    @days = clamp(days, 1, MAX_DAYS, default: 7)
    @kinds = normalize_kinds(kind)
  end

  def to
    from + (days - 1)
  end

  def results
    base_scope = Showing
      .live
      .joins(:cinema, release: :film)
      .merge(Cinema.geocoded)
      .where(starts_at: from.beginning_of_day..to.end_of_day)
      .where(Arel.sql("#{distance_sql} <= #{radius_miles}"))

    base_scope = base_scope.where(releases: { kind: kinds }) if kinds.any?

    # Wrapped in a subquery because `.count` on a relation carrying a computed
    # column folds the whole select list into COUNT(), which Postgres rejects.
    subquery = base_scope
      .select("showings.*", Arel.sql("#{distance_sql} AS distance_miles"))
      .to_sql

    Showing
      .from("(#{subquery}) AS showings")
      # preload, not includes: includes can collapse into a join that discards
      # the custom select, taking distance_miles with it.
      .preload(:cinema, release: :film)
      .order(Arel.sql("starts_at, distance_miles"))
  end

  def grouped_by_day
    results.group_by { |showing| showing.starts_at.to_date }
           .sort.to_h
  end

  private

  def distance_sql
    @distance_sql ||= Geo::Haversine.distance_sql(latitude: latitude, longitude: longitude,
                                                  table: "cinemas")
  end

  def clamp(value, minimum, maximum, default:)
    number = Integer(value, exception: false) || Float(value, exception: false)
    return default if number.nil?

    number.to_i.clamp(minimum, maximum)
  end

  # An unrecognised kind is dropped rather than applied, so a mistyped query
  # parameter shows everything instead of nothing.
  def normalize_kinds(kind)
    Array(kind).map(&:to_s) & Release::KINDS
  end
end
