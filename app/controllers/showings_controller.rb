class ShowingsController < ApplicationController
  before_action :authenticate_user!

  def index
    @user = current_user
    return unless @user.located?

    @query = ShowingsNearQuery.new(
      latitude: @user.home_latitude, longitude: @user.home_longitude,
      radius: @user.search_radius_miles, user: @user
    )
    @days = @query.by_day
  end
end
