# Follows and unfollows a cinema for the viewer, then returns to the page the button
# was on. Someone without an account becomes a guest with their first follow.
class FollowsController < ApplicationController
  # Not the app's cache, which is a database: visitors' addresses are only kept in memory.
  # Has room for about 3,000 of them.
  NEW_GUEST_COUNTS = ActiveSupport::Cache::MemoryStore.new(size: 1.megabyte)

  # New guests from one connection, as each follow makes us fetch from the chains.
  rate_limit to: 30, within: 1.hour, only: :create, if: -> { viewer.nil? }, with: :refuse_new_guest, store: NEW_GUEST_COUNTS

  def create
    cinema = Cinema.scrapable.find(params[:cinema_id])
    if follow(cinema)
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

  # A guest can be deleted once this request has found them, by a move in another tab
  # or the nightly job. They then start again as a new guest.
  def follow(cinema)
    (viewer || new_guest).follow(cinema)
  rescue ActiveRecord::RecordNotFound
    raise unless viewer.guest?

    new_guest.follow(cinema)
  end

  def new_guest = User.create_guest!.tap { |guest| remember_guest(guest) }

  def refuse_new_guest
    return_to_results alert: "Too many people are starting to follow cinemas from your connection. Try again in an hour."
  end

  def return_to_results(**flash)
    redirect_back_or_to cinemas_path, allow_other_host: false, status: :see_other, **flash
  end
end
