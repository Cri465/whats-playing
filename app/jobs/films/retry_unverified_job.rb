module Films
  # Daily: asks TMDB again about unverified films not looked at in the last 24 hours,
  # skipping those already waiting on an admin's choice.
  class RetryUnverifiedJob < ApplicationJob
    queue_as :within_1_day

    def perform
      return unless Tmdb.configured?

      Film.unverified
          .where(tmdb_checked_at: [ nil, ...24.hours.ago ])
          .where.not(id: FilmCandidate.pending.select(:film_id))
          .find_each { VerifyJob.perform_later(_1) }
    end
  end
end
