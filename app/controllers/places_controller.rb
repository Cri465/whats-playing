# Places to offer while a name is being typed, as list options for the search box
# to show. Postcodes are never looked up.
class PlacesController < ApplicationController
  before_action :authenticate_user!

  def index
    @locations = Place.suggest(text_param(:q)).map { |place| Location.of(place) }
    render layout: false
  end
end
