# A user following a cinema. This is what makes a cinema worth scraping, so it
# is load-bearing rather than a convenience.
class UserCinema < ApplicationRecord
  belongs_to :user
  belongs_to :cinema

  validates :cinema_id, uniqueness: { scope: :user_id }

  scope :active, -> { where(muted: false) }
end
