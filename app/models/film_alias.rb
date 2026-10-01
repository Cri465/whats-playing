class FilmAlias < ApplicationRecord
  belongs_to :film, optional: true
  belongs_to :source_chain, class_name: "Chain", optional: true

  validates :raw_title, presence: true,
            uniqueness: { scope: :source_chain_id, case_sensitive: true }
  validates :confidence,
            numericality: { greater_than_or_equal_to: 0, less_than_or_equal_to: 1 }

  scope :unmatched, -> { where(film_id: nil) }
  scope :matched, -> { where.not(film_id: nil) }
end
