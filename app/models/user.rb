class User < ApplicationRecord
  devise :database_authenticatable, :registerable,
         :recoverable, :rememberable, :validatable
  has_many :user_cinemas, dependent: :destroy
  has_many :cinemas, through: :user_cinemas
  has_many :user_films, dependent: :destroy
  has_many :films, through: :user_films

  URGENT_LIMIT = 10

  validates :search_radius_miles, numericality: { only_integer: true, greater_than_or_equal_to: 1, less_than_or_equal_to: 500 }
  validates :home_latitude, numericality: { greater_than_or_equal_to: -90, less_than_or_equal_to: 90 }, allow_nil: true
  validates :home_longitude, numericality: { greater_than_or_equal_to: -180, less_than_or_equal_to: 180 }, allow_nil: true

  def located?
    home_latitude.present? && home_longitude.present?
  end

  def followed_cinemas
    cinemas.merge(UserCinema.where(muted: false)).reorder("user_cinemas.created_at desc")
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

  def follow(cinema)
    user_cinemas.find_or_create_by!(cinema:)
  end

  def unfollow(cinema)
    user_cinemas.where(cinema:).destroy_all
  end

  def mute(cinema)
    user_cinemas.find_by!(cinema:).update!(muted: true)
  end

  def unmute(cinema)
    user_cinemas.find_by!(cinema:).update!(muted: false)
  end
end
