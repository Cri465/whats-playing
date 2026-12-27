class ApplicationController < ActionController::Base
  include RemembersGuests # first, so a guest's cinemas are moved before the visit refresh
  include RefreshesFollowedCinemas

  # Only allow modern browsers supporting webp images, web push, badges, import maps, CSS nesting, and CSS :has.
  allow_browser versions: :modern

  # Changes to the importmap will invalidate the etag for HTML responses
  stale_when_importmap_changes

  private

  # Anything but plain text, such as nested parameters, counts as blank.
  def text_param(name) = params[name].is_a?(String) ? params[name].strip : ""
end
