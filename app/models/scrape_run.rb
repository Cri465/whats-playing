# One execution of one scraper against one chain. Provenance only: a
# ScrapeRun says nothing about a film's theatrical life — that is Release.
class ScrapeRun < ApplicationRecord
  STATUSES = %w[running succeeded failed].freeze

  belongs_to :chain
  has_many :showings, dependent: :nullify

  validates :status, inclusion: { in: STATUSES }

  scope :succeeded, -> { where(status: "succeeded") }
  scope :failed, -> { where(status: "failed") }

  def duration_seconds
    return nil if started_at.nil? || finished_at.nil?

    finished_at - started_at
  end
end
