class Showing < ApplicationRecord
  belongs_to :release
  belongs_to :cinema
  belongs_to :scrape_run, optional: true

  normalizes :screen_name, with: ->(value) { value.to_s }, apply_to_nil: true

  validates :starts_at, presence: true
  validates :screen_name, uniqueness: { scope: %i[cinema_id release_id starts_at] }

  scope :live, -> { where(withdrawn_at: nil) }
  scope :upcoming, -> { where("showings.starts_at > ?", Time.current) }

  delegate :film, to: :release
end
