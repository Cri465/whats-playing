class User < ApplicationRecord
  devise :database_authenticatable, :registerable,
         :recoverable, :rememberable, :validatable
  has_many :user_cinemas, dependent: :destroy
  has_many :cinemas, through: :user_cinemas
  has_many :user_films, dependent: :destroy
  has_many :films, through: :user_films

  # People using the site without an account: no email or password.
  scope :guests, -> { where(guest: true) }

  URGENT_LIMIT = 10
  GUEST_LIMIT = 30
  GUEST_KEPT = 90.days # since the last visit

  def self.create_guest!
    create!(guest: true, last_visited_at: Time.current)
  end

  def followed_cinemas
    cinemas.reorder("user_cinemas.created_at desc")
  end

  # Queues refreshes for the stale followed cinemas, newest follow first: the first
  # URGENT_LIMIT urgently, the rest in the background. Returns the cinemas queued.
  def refresh_stale_cinemas
    followed = followed_cinemas.to_a
    stale_ids = Cinema.stale_for_refresh.where(id: followed.map(&:id)).pluck(:id).to_set
    stale = followed.select { |cinema| stale_ids.include?(cinema.id) }
    urgent, rest = stale.first(URGENT_LIMIT), stale.drop(URGENT_LIMIT)
    Showings::QueueRefresh.call(urgent, queue: "within_5_seconds") +
      Showings::QueueRefresh.call(rest, queue: "within_5_minutes")
  end

  # Returns the follow, or nil if a guest already follows GUEST_LIMIT others.
  def follow(cinema)
    # Locked, so two follows at once can't both be the last one allowed, and a follow
    # and a move of the same cinema can't each wait for the other.
    with_lock do
      next if guest? && user_cinemas.where.not(cinema:).count >= GUEST_LIMIT

      user_cinemas.find_or_create_by!(cinema:)
    end
  end

  def unfollow(cinema)
    user_cinemas.where(cinema:).destroy_all
  end

  # Moves a guest's follows here and deletes the guest. Does nothing if the guest has
  # gone, or is an account. Both are locked, so neither gains a follow meanwhile.
  def take_follows_from(guest)
    with_lock do
      guest = User.guests.lock.find_by(id: guest.id)
      next unless guest

      guest.user_cinemas.where.not(cinema_id: user_cinemas.select(:cinema_id)).update_all(user_id: id)
      guest.destroy!
    end
  end

  private

  def email_required?
    !guest? && super
  end

  def password_required?
    !guest? && super
  end
end
