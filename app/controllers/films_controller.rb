# The films on at the signed-in user's cinemas, one London day at a time. The day
# and filter come from the address, and nonsense there means today and everything.
class FilmsController < ApplicationController
  DAYS_AHEAD = 365

  before_action :authenticate_user!
  before_action :read_choices

  def index
    @cinema_names = current_user.followed_cinemas.reorder(:name, :id).pluck(:name)
    @listings = @cinema_names.any? ? films_showing.films : []
  end

  # One film's times. The part inside its frame is what the wall loads, so a film
  # that has gone says so there rather than failing.
  def show
    @film = Film.find_by(id: params[:id])
    @showings = @film ? films_showing.times(@film) : {}
  end

  private

  def read_choices
    @today = Date.current
    @day = day_param || @today
    @only = text_param(:only).presence_in(FilmsShowingQuery::FILTERS)
  end

  # The ISO date asked for, if it's one that can be listed.
  def day_param
    text = text_param(:day)
    return unless text.match?(/\A\d{4}-\d{2}-\d{2}\z/)

    day = Date.iso8601(text)
    day if day.between?(@today, @today + DAYS_AHEAD)
  rescue Date::Error
    nil
  end

  def films_showing = FilmsShowingQuery.new(cinemas: current_user.followed_cinemas, day: @day, only: @only)
end
