# The films on at the signed-in user's cinemas, one London day at a time or all
# together. The day and filters come from the address, and nonsense there means
# today and everything.
class FilmsController < ApplicationController
  DAYS_AHEAD = 365
  # The days the row always offers, today included, showings or not.
  DAYS_ALWAYS_SHOWN = 14

  before_action :authenticate_user!
  before_action :leave_session_alone, only: %i[show days], if: :turbo_frame_request?
  before_action :read_choices

  # Every film with a showing to come, whatever its days.
  def index
    @following = current_user.followed_cinemas.exists?
    return unless @following

    showing = films_showing(day: nil)
    @listings = showing.films
    @available = showing.available_filters
  end

  def by_day
    @unmatched_count = FilmAlias.unmatched.count if current_user.admin?
    @cinema_names = current_user.followed_cinemas.reorder(:name, :id).pluck(:name)
    return @listings = [] if @cinema_names.empty?

    showing = films_showing
    @listings = showing.films
    @days = day_row(showing.days)
  end

  # One film's times. The part inside its frame is what the wall loads, so a film
  # that has gone says so there rather than failing.
  def show
    @film = Film.find_by(id: params[:id])
    @showings = @film ? films_showing.times(@film) : {}
  end

  # The days one film is on, and the times on one of them: its first, unless another
  # is asked for. A film that has gone says so in the frames, as in show.
  def days
    @film = Film.find_by(id: params[:id])
    @days = @film ? films_showing.days(@film).select { |day| day <= @today + DAYS_AHEAD } : []
    @day = @days.first unless @days.include?(@day)
    @showings = @day ? films_showing.times(@film) : {}
  end

  private

  # The session lives in its cookie. A reply loading ahead that sent it again could
  # arrive after signing out, and sign the person back in.
  def leave_session_alone
    request.session_options[:skip] = true
  end

  def read_choices
    @today = Date.current
    @day = day_param || @today
    @only = FilmsShowingQuery::FILTERS & text_param(:only).split(",")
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

  # The next fortnight, then the later days with something on, and always the
  # chosen one.
  def day_row(days_with_showings)
    fortnight = (@today...(@today + DAYS_ALWAYS_SHOWN)).to_a
    later = days_with_showings.select { |day| day > fortnight.last && day <= @today + DAYS_AHEAD }
    (fortnight | later | [ @day ]).sort
  end

  def films_showing(day: @day)
    FilmsShowingQuery.new(cinemas: current_user.followed_cinemas, day: day, only: @only)
  end
end
