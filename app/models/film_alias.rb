class FilmAlias < ApplicationRecord
  belongs_to :source_chain, class_name: "Chain", optional: true, inverse_of: :film_aliases
  belongs_to :film, optional: true, inverse_of: :film_aliases

  # The chain's own poster. Only an https address is kept, as browsers load it straight from there.
  normalizes :poster_url, with: ->(value) { value.strip.then { |url| url if https?(url) } }

  validates :raw_title, presence: true
  validates :raw_title, uniqueness: { scope: :source_chain_id }
  validates :confidence, numericality: { greater_than_or_equal_to: 0, less_than_or_equal_to: 1 }

  scope :unmatched, -> { where(film_id: nil) }

  def self.https?(url)
    uri = URI.parse(url)
    uri.is_a?(URI::HTTPS) && uri.host.present?
  rescue URI::InvalidURIError
    false
  end
end
