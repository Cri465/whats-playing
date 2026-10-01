# One screening: one film, at one cinema, at one time, on one screen.
class Showing < ApplicationRecord
  belongs_to :release
  belongs_to :cinema
  belongs_to :scrape_run, optional: true

  has_one :film, through: :release

  before_validation { self.screen_name = screen_name.to_s }

  validates :starts_at, presence: true

  scope :live, -> { where(withdrawn_at: nil) }
  scope :withdrawn, -> { where.not(withdrawn_at: nil) }
  scope :upcoming, ->(from = Time.current) { where(starts_at: from..) }
  scope :between, lambda { |from_date, to_date|
    where(starts_at: from_date.to_date.beginning_of_day..to_date.to_date.end_of_day)
  }

  def special?
    release.kind != "wide"
  end
end
