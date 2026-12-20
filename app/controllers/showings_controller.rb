class ShowingsController < ApplicationController
  before_action :authenticate_user!

  def index
    @user = current_user
    @unmatched_count = FilmAlias.unmatched.count
    return unless @user.located?

    # A blank radius means the user's own; junk is left for the query to default.
    @query = ShowingsNearQuery.new(
      latitude: @user.home_latitude, longitude: @user.home_longitude,
      radius: params[:radius].presence || @user.search_radius_miles,
      days: params[:days], kinds: params[:kind], user: @user
    )
    @days = @query.by_day
  end
end
