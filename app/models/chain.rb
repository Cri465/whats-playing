class Chain < ApplicationRecord
  has_many :cinemas, dependent: :destroy

  validates :name, :slug, :scraper_key, :base_url, presence: true
  validates :slug, uniqueness: true
  validates :refresh_interval_hours, numericality: { only_integer: true, greater_than: 0 }

  scope :active, -> { where(active: true) }
end
