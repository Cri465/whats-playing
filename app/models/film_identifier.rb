class FilmIdentifier < ApplicationRecord
  SCHEMES = %w[odeon vue cineworld boxoffice moviexchange].freeze

  belongs_to :film, inverse_of: :identifiers

  validates :scheme, presence: true
  validates :scheme, inclusion: { in: SCHEMES }, allow_blank: true
  validates :value, presence: true
  validates :value, uniqueness: { scope: :scheme }
end
