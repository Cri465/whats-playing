class Chain < ApplicationRecord
  has_many :cinemas, dependent: :destroy
  has_many :scrape_runs, dependent: :destroy
  has_many :film_aliases, foreign_key: :source_chain_id, inverse_of: :source_chain, dependent: :destroy

  validates :name, :slug, :scraper_key, :base_url, presence: true
  validates :slug, uniqueness: true
  validates :refresh_interval_hours, numericality: { only_integer: true, greater_than: 0 }
  validates :refresh_window_minutes, numericality: { only_integer: true, greater_than: 0 }

  scope :active, -> { where(active: true) }
end
