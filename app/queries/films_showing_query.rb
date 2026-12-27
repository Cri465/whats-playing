# The films on at some cinemas on one London day, or with no day on any, among
# showings not yet started.
class FilmsShowingQuery
  # What each filter asks of a showing.
  CONDITIONS = {
    "premium" => "showings.premium_screen",
    "subtitled" => "'subtitled' = ANY (showings.formats)",
    "audio_described" => "'audio described' = ANY (showings.formats)",
    # A subselect, as films already joins releases.
    "re_release" => "showings.release_id IN (SELECT id FROM releases WHERE kind = 're_release')"
  }.freeze
  FILTERS = CONDITIONS.keys.freeze

  Listing = Data.define(:film, :first_at)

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
      .pluck("films.id", Arel.sql("MIN(showings.starts_at)"))
    films = Film.where(id: rows.map(&:first)).index_by(&:id)

    rows.map { |film_id, first_at| Listing.new(film: films.fetch(film_id), first_at: first_at.in_time_zone) }
  end

  # The film's showings by cinema, cinemas by name and showings by time.
  def times(film)
    on_the_day.of_film(film)
      .order("cinemas.name", "cinemas.id", :starts_at, :id)
      .preload(:cinema, :release)
      .group_by(&:cinema)
  end

  # Every London day from today with a showing, in order, whatever day is. Given a
  # film, only the days that's on.
  def days(film = nil)
    showings = film ? matching.of_film(film) : matching
    london_date = Arel.sql(Showing.sanitize_sql([ "(showings.starts_at AT TIME ZONE 'UTC' AT TIME ZONE ?)::date", Time.zone.tzinfo.name ]))
    showings.group(london_date).order(london_date).pluck(london_date)
  end

  # The filters that some showing matches as well as all those chosen, which may be
  # among them.
  def available_filters
    found = on_the_day.pick(*CONDITIONS.values.map { |condition| Arel.sql("bool_or(#{condition})") })
    FILTERS.zip(found).filter_map { |filter, any| filter if any }
  end

  private

  def on_the_day
    return matching unless @day

    matching.where(starts_at: @day.in_time_zone...(@day + 1).in_time_zone)
  end

  # Every showing that could be listed, on any day.
  def matching
    scope = Showing.live.upcoming
      .joins(cinema: :chain)
      .merge(Cinema.active)
      .merge(Chain.active)
      .where(cinema_id: @cinemas.select(:id))

    CONDITIONS.values_at(*@only).reduce(scope) { |filtered, condition| filtered.where(condition) }
  end
end
