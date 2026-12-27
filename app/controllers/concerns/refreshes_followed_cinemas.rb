# Once per visit (30 minutes), queues refreshes for the viewer's stale followed cinemas:
# the most recently followed few urgently, the rest in the background.
module RefreshesFollowedCinemas
  extend ActiveSupport::Concern

  VISIT_LENGTH = 30.minutes

  included do
    # Not for a frame, whose reply could arrive after signing out or in, and bring the
    # guest's cookie back. The page holding it has saved the visit.
    before_action :refresh_followed_cinemas, if: :viewer, unless: :turbo_frame_request?
  end

  private

  def refresh_followed_cinemas
    refreshed_at = session[:refreshed_at]
    return if refreshed_at && Time.zone.at(refreshed_at) > VISIT_LENGTH.ago

    remember_visit(viewer) if viewer.guest?
    viewer.refresh_stale_cinemas
    session[:refreshed_at] = Time.current.to_i
  rescue StandardError => error
    Rails.logger.error("Refreshing followed cinemas failed: #{error.class}: #{error.message}")
  end
end
