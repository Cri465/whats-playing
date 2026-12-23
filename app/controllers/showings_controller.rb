class ShowingsController < ApplicationController
  before_action :authenticate_user!

  def index
    @unmatched_count = FilmAlias.unmatched.count
    @following = current_user.followed_cinemas.exists?
    return unless @following

    @query = FollowedShowingsQuery.new(user: current_user, days: params[:days], kinds: params[:kind])
    @days = @query.by_day
  end
end
