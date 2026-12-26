module Films
  # Asks TMDB about a verified film again and saves what has changed.
  class RefreshDetailsJob < ApplicationJob
    queue_as :within_1_day
    retry_on Tmdb::Error, wait: :polynomially_longer, attempts: 5
    discard_on(Tmdb::Unauthorized) { |_job, error| Rails.logger.warn("TMDB refresh skipped: #{error.message}") }
    discard_on ActiveJob::DeserializationError

    def perform(film)
      return unless film.verified?

      RefreshDetails.call(film, Tmdb.client.movie(Integer(film.tmdb_id)))
    end
  end
end
