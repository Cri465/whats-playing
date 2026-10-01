class Cinema < ApplicationRecord
  belongs_to :chain
  has_many :showings, dependent: :destroy
  has_many :user_cinemas, dependent: :destroy
  has_many :followers, through: :user_cinemas, source: :user

  validates :name, presence: true
  validates :site_slug, uniqueness: { scope: :chain_id }, allow_nil: true
  validates :latitude, numericality: { greater_than_or_equal_to: -90, less_than_or_equal_to: 90 },
            allow_nil: true
  validates :longitude, numericality: { greater_than_or_equal_to: -180, less_than_or_equal_to: 180 },
            allow_nil: true

  scope :active, -> { where(active: true) }
  scope :geocoded, -> { where.not(latitude: nil).where.not(longitude: nil) }

  scope :scrapable, -> { active.where.not(site_slug: nil).joins(:chain).merge(Chain.active) }

  scope :followed, lambda {
    where(id: UserCinema.active.select(:cinema_id))
  }

  # Phase 2 schedules work over this scope, staggered through the day rather
  # than as one nightly batch. The interval is a per-chain column, so a chain
  # that needs six hours is a data change, not a code change.
  scope :due_for_refresh, lambda {
    scrapable
      .followed
      .where(
        "cinemas.last_scraped_at IS NULL OR " \
        "cinemas.last_scraped_at < (NOW() - (chains.refresh_interval_hours * INTERVAL '1 hour'))"
      )
  }

  def coordinates
    return nil if latitude.nil? || longitude.nil?

    [ latitude.to_f, longitude.to_f ]
  end
end
