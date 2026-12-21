class Chain < ApplicationRecord
  has_many :cinemas, dependent: :destroy
  has_many :scrape_runs, dependent: :destroy
  has_many :film_aliases, foreign_key: :source_chain_id, inverse_of: :source_chain, dependent: :destroy

  validates :name, :slug, :scraper_key, :base_url, presence: true
  validates :slug, uniqueness: true
  validates :refresh_interval_hours, numericality: { only_integer: true, greater_than: 0 }
  validates :refresh_window_minutes, numericality: { only_integer: true, greater_than: 0 }

  scope :active, -> { where(active: true) }

  # Queues RefreshChainJob, which force-refreshes in the background every
  # followed, scrapable cinema in the chain, whether or not it is stale.
  def refresh
    Showings::RefreshChainJob.perform_later(slug)
  end

  # Fetches showings immediately, for the given cinemas or all of them. Only
  # followed (unmuted), scrapable cinemas are fetched; otherwise the run
  # succeeds and imports nothing.
  def refresh_now(cinemas: nil)
    Showings::Importer.call(chain: self, cinemas:)
  end

  # The gem this chain is read through. Raises KeyError for a chain without one.
  def gem
    ChainGems.fetch(scraper_key)
  end

  def sync_cinemas
    Cinemas::Sync.call(gem)
  end
end
