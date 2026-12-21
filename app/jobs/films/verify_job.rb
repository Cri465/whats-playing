module Films
  # Asks TMDB which film an unverified film is: verifies a clear match, stores borderline
  # candidates for an admin, and notes when it last looked.
  class VerifyJob < ApplicationJob
    queue_as :within_5_minutes
    retry_on Tmdb::Error, wait: :polynomially_longer, attempts: 5
    retry_on ActiveRecord::RecordNotUnique, attempts: 3
    discard_on(Tmdb::Unauthorized) { |_job, error| Rails.logger.warn("TMDB lookup skipped: #{error.message}") }
    discard_on ActiveJob::DeserializationError
    discard_on ActiveRecord::RecordNotFound
    discard_on Verify::AlreadyVerified

    def perform(film)
      return if film.verified?

      result = TmdbMatch.call(film, client: Tmdb.client)
      case result.outcome
      when :clear then film = Verify.call(film, result.movie)
      when :borderline then replace_candidates(film, result.candidates)
      end
      film.update!(tmdb_checked_at: Time.current) if Film.exists?(film.id)
    end

    private

    def replace_candidates(film, movies)
      return if film.candidates.rejected.exists?

      film.transaction do
        if Film.lock.exists?(film.id)
          film.candidates.pending.delete_all
          film.candidates << movies.map { FilmCandidate.from_movie(_1) }
        end
      end
    end
  end
end
