module Showings
  # Refreshes one cinema's showings. Unless forced, does nothing when the cinema was scraped
  # within its chain's refresh window. Two refreshes of one cinema never overlap: the second
  # is parked until the first finishes.
  class RefreshCinemaJob < ApplicationJob
    queue_as :within_5_seconds
    limits_concurrency key: ->(cinema, **) { cinema.id }, duration: 30.minutes
    discard_on ActiveJob::DeserializationError

    def perform(cinema, force: false)
      return if !force && cinema.scraped_within_window?

      Importer.call(chain: cinema.chain, cinemas: [ cinema ])
    end
  end
end
