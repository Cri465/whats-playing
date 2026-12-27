# Finds who is looking: the signed-in account, or the guest this browser's cookie
# remembers, or nobody.
module RemembersGuests
  extend ActiveSupport::Concern

  included do
    helper_method :viewer
    # Not for a frame: the films pages leave the session alone in one, so the visit
    # couldn't be forgotten. The next full page does it.
    before_action :keep_guest_cinemas, if: :current_user, unless: :turbo_frame_request?
  end

  private

  def viewer = current_user || remembered_guest

  # Only ever a guest, so that the cookie can't open an account. Looked up once a
  # request for each id the cookie has, found or not.
  def remembered_guest
    id = cookies.signed[:guest]
    @guests_by_id ||= Hash.new { |guests, id| guests[id] = User.guests.find_by(id:) }
    @guests_by_id[id] if id
  end

  def remember_guest(guest)
    cookies.signed[:guest] = { value: guest.id, expires: User::GUEST_KEPT, httponly: true, same_site: :lax, secure: request.ssl? }
  end

  # On the first page after signing up or in, however that was done, moves the guest's
  # cinemas to the account. If that fails, the cookie stays and the next page tries again.
  def keep_guest_cinemas
    return unless (guest = remembered_guest)

    current_user.take_follows_from(guest)
    cookies.delete(:guest)
    session.delete(:refreshed_at) # that was the guest's visit, and the account's starts now
  rescue StandardError => error
    Rails.logger.error("Keeping a guest's cinemas failed: #{error.class}: #{error.message}")
  end

  # Keeps the guest and their cookie for another 90 days.
  def remember_visit(guest)
    guest.touch(:last_visited_at)
    remember_guest(guest)
  end

  # The viewer's, newest follow first.
  def followed_cinemas = viewer&.followed_cinemas || Cinema.none
end
