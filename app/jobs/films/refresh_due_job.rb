module Films
  # Daily: refreshes verified films whose TMDB details are over 30 days old.
  class RefreshDueJob < ApplicationJob
    queue_as :within_1_day

    def perform
      return unless Tmdb.configured?

      Film.verified.where(tmdb_checked_at: [ nil, ...30.days.ago ]).find_each { RefreshDetailsJob.perform_later(_1) }
    end
  end
end
