class UserCinema < ApplicationRecord
  belongs_to :user
  belongs_to :cinema

  validates :cinema_id, uniqueness: { scope: :user_id }

  after_create_commit :queue_refresh, unless: -> { muted? || Current.skip_refresh }

  private

  def queue_refresh
    Showings::QueueRefresh.call([ cinema ], queue: "within_5_seconds")
  end
end
