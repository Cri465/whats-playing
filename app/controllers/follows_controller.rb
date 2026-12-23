# Follows and unfollows a cinema for the signed-in user, then returns to the page
# the button was on.
class FollowsController < ApplicationController
  before_action :authenticate_user!

  def create
    current_user.follow(Cinema.scrapable.find(params[:cinema_id]))
    return_to_results
  end

  def destroy
    current_user.unfollow(Cinema.find(params[:cinema_id]))
    return_to_results
  end

  private

  def return_to_results
    redirect_back_or_to cinemas_path, allow_other_host: false, status: :see_other
  end
end
