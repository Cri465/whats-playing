class Showing < ApplicationRecord
  belongs_to :release
  belongs_to :cinema
  belongs_to :scrape_run, optional: true

  normalizes :screen_name, with: ->(value) { value.to_s }, apply_to_nil: true

  validates :starts_at, presence: true
  validates :screen_name, uniqueness: { scope: %i[cinema_id release_id starts_at] }

  scope :live, -> { where(withdrawn_at: nil) }
  scope :upcoming, -> { where("showings.starts_at > ?", Time.current) }
  scope :premium, -> { where(premium_screen: true) }
  scope :of_film, ->(film) { where(release_id: Release.where(film: film).select(:id)) }

  # Each cinema's earliest live, upcoming showing among those chained before it,
  # soonest first. Filter first: anything chained after only narrows the result.
  scope :next_per_cinema, -> {
    earliest = live.upcoming.reorder(:cinema_id, :starts_at, :id).select("DISTINCT ON (showings.cinema_id) showings.id")
    where(id: earliest).reorder(:starts_at, :id)
  }

  delegate :film, to: :release
end
