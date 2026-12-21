# One execution of one chain's scraper.
class ScrapeRun < ApplicationRecord
  STATUSES = %w[running succeeded failed].freeze

  belongs_to :chain
  has_many :showings, dependent: :nullify

  validates :status, presence: true
  validates :status, inclusion: { in: STATUSES }, allow_blank: true

  def succeed! = update!(status: "succeeded", finished_at: Time.current)

  # The run row is made outside the importer's transaction, so it survives the
  # rollback; reloading drops the counts the rollback undid.
  def fail!(error)
    reload.update!(status: "failed", finished_at: Time.current,
                   error_message: "#{error.class}: #{error.message} (#{error.backtrace&.first})")
  end

  # "succeeded, 3 created, 2 updated, 1 skipped", plus ": <error>" when there is one.
  def summary
    text = "#{status}, #{showings_created} created, #{showings_updated} updated, #{showings_skipped} skipped"
    text += ": #{error_message}" if error_message.present?
    text
  end
end
