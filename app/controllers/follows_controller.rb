# Follows and unfollows a cinema for the viewer, then returns to the page the button
# was on. Someone without an account becomes a guest with their first follow.
class FollowsController < ApplicationController
  def create
    cinema = Cinema.scrapable.find(params[:cinema_id])
    if (viewer || new_guest).follow(cinema)
      return_to_results
    else
      return_to_results alert: "You can follow up to #{User::GUEST_LIMIT} cinemas without an account. Sign up to follow more."
    end
  end

  def destroy
    viewer&.unfollow(Cinema.find(params[:cinema_id]))
    return_to_results
  end

  private

  def new_guest = User.create_guest!.tap { |guest| remember_guest(guest) }

  def return_to_results(**flash)
    redirect_back_or_to cinemas_path, allow_other_host: false, status: :see_other, **flash
  end
end
