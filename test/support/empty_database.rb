# For tests that are about an empty database: clears the fixtures first.
module EmptyDatabase
  extend ActiveSupport::Concern

  included do
    setup { [ Showing, Release, Film, Cinema, Chain, User, Place ].each(&:delete_all) }
  end
end
