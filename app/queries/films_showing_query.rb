# The films on at some cinemas on one London day, among showings not yet started.
class FilmsShowingQuery
  FILTERS = %w[premium subtitled audio_described re_release].freeze

  Listing = Data.define(:film, :cinema_names, :first_at, :last_at, :formats)

  # cinemas is a Cinema relation. only lists the FILTERS a showing must all match;
  # other names in it, and anything that isn't a list, are ignored.
  def initialize(cinemas:, day:, only: [])
    @cinemas = cinemas
    @day = day
    @only = only.is_a?(Array) ? FILTERS & only : []
  end

  # Most showings first, then by title. The database does the grouping, so no
  # showing is loaded.
  def films
    rows = on_the_day.joins(release: :film)
      .group("films.id")
      .order(Arel.sql("COUNT(*) DESC"), "films.title", "films.id")
      .pluck("films.id",
             Arel.sql("array_agg(DISTINCT cinemas.name ORDER BY cinemas.name)"),
             Arel.sql("MIN(showings.starts_at)"),
             Arel.sql("MAX(showings.starts_at)"),
             # Each different list of formats once: arrays of different lengths can't be aggregated as arrays.
             Arel.sql("jsonb_agg(DISTINCT to_jsonb(showings.formats))"))
    films = Film.where(id: rows.map(&:first)).index_by(&:id)

    rows.map do |film_id, cinema_names, first_at, last_at, formats|
      Listing.new(film: films.fetch(film_id), cinema_names: cinema_names, first_at: first_at.in_time_zone,
                  last_at: last_at.in_time_zone, formats: formats.flatten.uniq.sort)
    end
  end

  # The film's showings by cinema, cinemas by name and showings by time.
  def times(film)
    on_the_day.of_film(film)
      .order("cinemas.name", "cinemas.id", :starts_at, :id)
      .preload(:cinema, :release)
      .group_by(&:cinema)
  end

  # Every London day from today with a showing, in order, whatever day is.
  def days
    london_date = Arel.sql(Showing.sanitize_sql([ "(showings.starts_at AT TIME ZONE 'UTC' AT TIME ZONE ?)::date", Time.zone.tzinfo.name ]))
    matching.group(london_date).order(london_date).pluck(london_date)
  end

  private

  def on_the_day
    matching.where(starts_at: @day.in_time_zone...(@day + 1).in_time_zone)
  end

  # Every showing that could be listed, on any day.
  def matching
    scope = Showing.live.upcoming
      .joins(cinema: :chain)
      .merge(Cinema.active)
      .merge(Chain.active)
      .where(cinema_id: @cinemas.select(:id))

    @only.reduce(scope) { |filtered, only| filtered_by(filtered, only) }
  end

  def filtered_by(scope, only)
    case only
    when "premium" then scope.premium
    when "subtitled" then having_format(scope, "subtitled")
    when "audio_described" then having_format(scope, "audio described")
    # A subselect, as films already joins releases.
    when "re_release" then scope.where(release_id: Release.where(kind: "re_release").select(:id))
    end
  end

  def having_format(scope, format) = scope.where("? = ANY (showings.formats)", format)
end
