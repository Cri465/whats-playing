# A TMDB film that might be the one an unverified film is, awaiting an admin's decision.
class FilmCandidate < ApplicationRecord
  STATUSES = %w[pending rejected].freeze

  belongs_to :film, inverse_of: :candidates

  scope :pending, -> { where(status: "pending") }
  scope :rejected, -> { where(status: "rejected") }

  validates :tmdb_id, presence: true
  validates :tmdb_id, uniqueness: { scope: :film_id }
  validates :title, presence: true
  validates :status, inclusion: { in: STATUSES }

  def self.from_movie(movie)
    new(tmdb_id: movie.id.to_s, title: movie.title, year: movie.year,
      runtime_minutes: movie.runtime, poster_path: movie.poster_path)
  end
end
