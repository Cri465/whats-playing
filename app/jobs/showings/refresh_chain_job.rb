module Showings
  # The master refresh for a chain: queues a forced refresh of each followed cinema. It never
  # imports itself.
  class RefreshChainJob < ApplicationJob
    queue_as :within_1_hour

    def perform(chain_slug)
      chain = Chain.active.find_by(slug: chain_slug)
      return Rails.logger.info("Refresh skipped: no active chain #{chain_slug.inspect}") unless chain

      chain.cinemas.active.where.not(site_slug: nil).followed.find_each do |cinema|
        RefreshCinemaJob.set(queue: "within_1_hour").perform_later(cinema, force: true)
      end
    end
  end
end
