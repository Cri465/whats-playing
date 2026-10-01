class Chain < ApplicationRecord
  has_many :cinemas, dependent: :destroy
  has_many :scrape_runs, dependent: :destroy
  # An alias records how one specific chain spelled a title, so it has no meaning
  # once that chain is gone. Nullifying would push it into the global-alias namespace
  # where it could collide with the partial unique index on raw_title WHERE source_chain_id IS NULL.
  has_many :film_aliases, foreign_key: :source_chain_id, dependent: :destroy

  validates :name, :slug, :scraper_key, :base_url, presence: true
  validates :slug, uniqueness: true
  validates :refresh_interval_hours, numericality: { greater_than: 0, only_integer: true }

  scope :active, -> { where(active: true) }
end
