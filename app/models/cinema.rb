class Cinema < ApplicationRecord
  belongs_to :chain
  has_many :showings, dependent: :destroy
  has_many :user_cinemas, dependent: :destroy

  normalizes :site_slug, with: ->(value) { value.strip.presence }

  validates :name, presence: true
  validates :site_slug, uniqueness: { scope: :chain_id }, allow_nil: true
  validates :listings_url, length: { maximum: 2000 }, allow_nil: true
  validates :latitude, numericality: { greater_than_or_equal_to: -90, less_than_or_equal_to: 90 }, allow_nil: true
  validates :longitude, numericality: { greater_than_or_equal_to: -180, less_than_or_equal_to: 180 }, allow_nil: true

  scope :active, -> { where(active: true) }
  scope :geocoded, -> { where.not(latitude: nil).where.not(longitude: nil) }

  # Followed by at least one user who hasn't muted it.
  scope :followed, -> {
    where(UserCinema.where("user_cinemas.cinema_id = cinemas.id").where(muted: false).arel.exists)
  }

  # Active, with a site slug, on an active chain.
  scope :scrapable, -> { active.where.not(site_slug: nil).joins(:chain).merge(Chain.active) }

  # Due: followed by someone who hasn't muted it, and never scraped or scraped
  # longer ago than its own chain's refresh interval.
  scope :due_for_refresh, -> {
    scrapable
      .followed
      .where("cinemas.last_scraped_at IS NULL OR cinemas.last_scraped_at < ?::timestamp - chains.refresh_interval_hours * INTERVAL '1 hour'", Time.current)
  }

  # Stale: neither scraped nor attempted within its own chain's refresh window.
  # Never scraped or attempted counts as stale.
  scope :stale_for_refresh, ->(now = Time.current) {
    scrapable
      .where("cinemas.last_scraped_at IS NULL OR cinemas.last_scraped_at <= ?::timestamp - chains.refresh_window_minutes * INTERVAL '1 minute'", now)
      .where("cinemas.refresh_attempted_at IS NULL OR cinemas.refresh_attempted_at <= ?::timestamp - chains.refresh_window_minutes * INTERVAL '1 minute'", now)
  }

  # The next showing here, of the film if one is given, or nil when none is
  # known yet. Any screen counts unless premium is true.
  def next_showing(film = nil, premium: false)
    upcoming = showings.live.upcoming
    upcoming = upcoming.of_film(film) if film
    upcoming = upcoming.premium if premium
    upcoming.order(:starts_at, :id).first
  end

  def next_premium_showing(film = nil) = next_showing(film, premium: true)

  def scraped_within_window?(now = Time.current)
    last_scraped_at.present? && last_scraped_at > now - chain.refresh_window_minutes.minutes
  end

  # Neither scraped nor attempted within the chain's refresh window.
  def stale?(now = Time.current)
    cutoff = now - chain.refresh_window_minutes.minutes
    [ last_scraped_at, refresh_attempted_at ].none? { |time| time.present? && time > cutoff }
  end

  # Queues a background refresh. Unforced, only a stale cinema is queued (and stamped);
  # forced, it is always queued and not stamped. Returns whether a job was queued.
  def refresh(queue: "within_5_seconds", force: false)
    return Showings::QueueRefresh.call([ self ], queue:).any? unless force

    Showings::RefreshCinemaJob.set(queue:).perform_later(self, force: true)
    true
  end

  # Fetches this cinema's showings immediately. Only fetched if it is followed
  # (unmuted) and scrapable; otherwise the run succeeds and imports nothing.
  def refresh_now
    Showings::Importer.call(chain:, cinemas: [ self ])
  end
end
