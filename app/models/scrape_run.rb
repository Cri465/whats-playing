# One execution of one chain's scraper.
class ScrapeRun < ApplicationRecord
  STATUSES = %w[running succeeded failed].freeze

  belongs_to :chain
  has_many :showings, dependent: :nullify

  validates :status, presence: true
  validates :status, inclusion: { in: STATUSES }, allow_blank: true
end
