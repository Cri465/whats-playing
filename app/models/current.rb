class Current < ActiveSupport::CurrentAttributes
  # Set to follow cinemas without queueing refreshes (seeds).
  attribute :skip_refresh
end
