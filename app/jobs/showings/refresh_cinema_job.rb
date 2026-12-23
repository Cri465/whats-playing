module Showings
  # Refreshes one cinema's showings. Unless forced, does nothing when the cinema was scraped
  # within its chain's refresh window. Two refreshes of one cinema never overlap: the second
  # is parked until the first finishes. A failed import is logged, and tried again if the
  # failure looks temporary.
  class RefreshCinemaJob < ApplicationJob
    class TemporaryFailure < StandardError; end

    queue_as :within_5_seconds
    limits_concurrency key: ->(cinema, **) { cinema.id }, duration: 30.minutes
    # The block stops the last attempt from raising: each failure is already logged and on its run.
    retry_on(TemporaryFailure, wait: :polynomially_longer, attempts: 3) { }
    discard_on ActiveJob::DeserializationError

    def perform(cinema, force: false)
      return if !force && cinema.scraped_within_window?

      run = cinema.refresh_now
      return unless run.failed?

      Rails.logger.error("Refreshing #{cinema.name} failed: #{run.error_message}")
      raise TemporaryFailure, run.error_message if run.temporary_failure?
    end
  end
end
