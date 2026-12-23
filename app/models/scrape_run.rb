# One execution of one chain's scraper.
class ScrapeRun < ApplicationRecord
  STATUSES = %w[running succeeded failed].freeze

  # Failures that may well pass on their own. The chain gems raise HTTP errors as
  # plain RuntimeErrors, so those are told by their message. A missing foreign key
  # means a film was merged into another while the import was saving.
  TEMPORARY_ERRORS = [ Timeout::Error, EOFError, SocketError, OpenSSL::SSL::SSLError, Errno::ECONNRESET, Errno::ECONNREFUSED,
                       Errno::EHOSTUNREACH, Errno::ENETUNREACH, ActiveRecord::Deadlocked,
                       ActiveRecord::InvalidForeignKey ].freeze
  TEMPORARY_HTTP_ERROR = /HTTP error (?:429|5\d\d)\b/

  # The exception given to fail!, known only to the process that ran the import.
  attr_reader :error

  belongs_to :chain
  has_many :showings, dependent: :nullify

  validates :status, presence: true
  validates :status, inclusion: { in: STATUSES }, allow_blank: true

  def succeed!(**counts) = update!(status: "succeeded", finished_at: Time.current, **counts)

  # The run row is made outside the importer's transaction, so it survives the
  # rollback; reloading drops anything the failed import left unsaved.
  def fail!(error)
    @error = error
    reload.update!(status: "failed", finished_at: Time.current,
                   error_message: "#{error.class}: #{error.message} (#{error.backtrace&.first})")
  end

  def failed? = status == "failed"

  def temporary_failure?
    case error
    when *TEMPORARY_ERRORS then true
    when RuntimeError then error.message.match?(TEMPORARY_HTTP_ERROR)
    else false
    end
  end

  # "succeeded, 3 created, 2 updated, 1 skipped", plus ": <error>" when there is one.
  def summary
    text = "#{status}, #{showings_created} created, #{showings_updated} updated, #{showings_skipped} skipped"
    text += ": #{error_message}" if error_message.present?
    text
  end
end
