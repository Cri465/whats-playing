class ShowingsController < ApplicationController
  before_action :authenticate_user!

  def index
    @unmatched_count = FilmAlias.unmatched.count
    @located = current_user.located?
    return unless @located

    @query = ShowingsNearQuery.new(
      latitude: current_user.home_latitude,
      longitude: current_user.home_longitude,
      radius_miles: params[:radius].presence || current_user.search_radius_miles,
      days: params[:days].presence || 7,
      kind: params[:kind].presence
    )
    @days_by_date = @query.grouped_by_day
  end
end
