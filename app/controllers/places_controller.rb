# Places to offer while a name is being typed, as list options for the search box
# to show. Postcodes are never looked up.
class PlacesController < ApplicationController
  # Suggestions can arrive late, and one that sent the session or the guest's cookie
  # again could undo signing in or out.
  skip_before_action :keep_guest_cinemas, :refresh_followed_cinemas

  def index
    @locations = Place.suggest(text_param(:q)).map { |place| Location.of(place) }
    render layout: false
  end
end
