# Once per visit (30 minutes), queues refreshes for the signed-in user's stale followed
# cinemas: the most recently followed few urgently, the rest in the background.
module RefreshesFollowedCinemas
  extend ActiveSupport::Concern

  VISIT_LENGTH = 30.minutes
  URGENT_LIMIT = 10

  included do
    before_action :refresh_followed_cinemas, if: :user_signed_in?
  end

  private

  def refresh_followed_cinemas
    refreshed_at = session[:refreshed_at]
    return if refreshed_at && Time.zone.at(refreshed_at) > VISIT_LENGTH.ago

    followed = current_user.cinemas.merge(UserCinema.where(muted: false)).reorder("user_cinemas.created_at desc").to_a
    stale_ids = Cinema.stale_for_refresh.where(id: followed.map(&:id)).pluck(:id).to_set
    stale = followed.select { |cinema| stale_ids.include?(cinema.id) }
    urgent, rest = stale.first(URGENT_LIMIT), stale.drop(URGENT_LIMIT)
    Showings::QueueRefresh.call(urgent, queue: "within_5_seconds")
    Showings::QueueRefresh.call(rest, queue: "within_5_minutes")
    session[:refreshed_at] = Time.current.to_i
  rescue StandardError => error
    Rails.logger.error("Refreshing followed cinemas failed: #{error.class}: #{error.message}")
  end
end
