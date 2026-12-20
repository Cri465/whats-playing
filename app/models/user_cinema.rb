class UserCinema < ApplicationRecord
  belongs_to :user
  belongs_to :cinema

  validates :cinema_id, uniqueness: { scope: :user_id }
end
