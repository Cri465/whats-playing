# Finds who is looking: the signed-in account, or the guest this browser's cookie
# remembers, or nobody.
module RemembersGuests
  extend ActiveSupport::Concern

  included do
    helper_method :viewer
  end

  private

  def viewer = current_user || remembered_guest

  # Only ever a guest, so that the cookie can't open an account.
  def remembered_guest
    id = cookies.signed[:guest]
    @remembered_guest ||= User.guests.find_by(id:) if id
  end

  def remember_guest(guest)
    cookies.signed[:guest] = { value: guest.id, expires: User::GUEST_KEPT, httponly: true, same_site: :lax, secure: request.ssl? }
  end

  # Keeps the guest and their cookie for another 90 days.
  def remember_visit(guest)
    guest.touch(:last_visited_at)
    remember_guest(guest)
  end

  # The viewer's, newest follow first.
  def followed_cinemas = viewer&.followed_cinemas || Cinema.none
end
