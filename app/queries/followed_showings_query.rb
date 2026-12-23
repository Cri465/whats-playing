# Live showings at the cinemas a user follows, wherever they are.
class FollowedShowingsQuery
  attr_reader :days, :kinds

  def initialize(user:, from: Date.current, days: 7, kinds: nil, film: nil, premium: false)
    @user = user
    @from = from
    @film = film
    @premium = premium
    @days = WholeNumber.parse(days, default: 7, range: 1..90)
    @kinds = Array(kinds).map(&:to_s).select { |kind| Release::KINDS.include?(kind) }.presence
  end

  def results
    @results ||= Showing.live
      .joins(cinema: :chain)
      .merge(Cinema.active)
      .merge(Chain.active)
      .where(cinema: @user.followed_cinemas.select(:id))
      .where(starts_at: window)
      .then { |scope| kinds ? scope.joins(:release).where(releases: { kind: kinds }) : scope }
      .then { |scope| @film ? scope.of_film(@film) : scope }
      .then { |scope| @premium ? scope.premium : scope }
      .order(:starts_at, "cinemas.name", :id)
      .preload(:cinema, release: :film)
  end

  def by_day
    results.group_by { |showing| showing.starts_at.in_time_zone.to_date }
  end

  private

  # Whole London days, the first day included.
  def window
    @from.in_time_zone...(@from + @days).in_time_zone
  end
end
