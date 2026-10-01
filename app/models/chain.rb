class Chain < ApplicationRecord
  has_many :cinemas, dependent: :destroy
  has_many :scrape_runs, dependent: :destroy

  validates :name, :slug, :scraper_key, :base_url, presence: true
  validates :slug, uniqueness: true
  validates :refresh_interval_hours, numericality: { greater_than: 0, only_integer: true }

  scope :active, -> { where(active: true) }
end
