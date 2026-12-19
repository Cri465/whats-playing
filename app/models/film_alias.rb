class FilmAlias < ApplicationRecord
  belongs_to :source_chain, class_name: "Chain", optional: true, inverse_of: :film_aliases
  belongs_to :film, optional: true, inverse_of: :film_aliases

  validates :raw_title, presence: true
  validates :raw_title, uniqueness: { scope: :source_chain_id }
  validates :confidence, numericality: { greater_than_or_equal_to: 0, less_than_or_equal_to: 1 }

  scope :unmatched, -> { where(film_id: nil) }
end
