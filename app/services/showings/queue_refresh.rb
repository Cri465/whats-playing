module Showings
  # Queues a refresh job for each of the given cinemas that is stale, keeping their order.
  # Stamps refresh_attempted_at so the same cinema isn't queued again within its window.
  class QueueRefresh
    def self.call(cinemas, queue:)
      new(cinemas, queue:).call
    end

    def initialize(cinemas, queue:)
      @cinemas = cinemas
      @queue = queue
    end

    def call
      stale_ids = Cinema.stale_for_refresh.where(id: @cinemas.map(&:id)).pluck(:id).to_set
      queued = @cinemas.select { |cinema| stale_ids.include?(cinema.id) }
      return queued if queued.empty?

      Cinema.where(id: queued.map(&:id)).update_all(refresh_attempted_at: Time.current)
      queued.each { |cinema| RefreshCinemaJob.set(queue: @queue).perform_later(cinema) }
      queued
    end
  end
end
