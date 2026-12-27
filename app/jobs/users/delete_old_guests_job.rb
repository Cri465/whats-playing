module Users
  # Daily: deletes guests not seen for User::GUEST_KEPT. The database deletes their follows.
  class DeleteOldGuestsJob < ApplicationJob
    queue_as :within_1_day

    def perform
      User.guests.where(last_visited_at: ...User::GUEST_KEPT.ago).delete_all
    end
  end
end
