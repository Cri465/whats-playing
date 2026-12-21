module Admin
  class FilmReviewsController < ApplicationController
    before_action :require_admin

    def index
      @films = Film.awaiting_review
                   .includes(:candidates, releases: { showings: { cinema: :chain } })
                   .sort_by { |film| [ first_showing(film) ? 0 : 1, first_showing(film)&.starts_at.to_i ] }
      @first_showings = @films.index_with { |film| first_showing(film) }
    end

    private

    def require_admin
      head :not_found unless current_user&.admin?
    end

    def first_showing(film)
      film.releases.flat_map(&:showings).min_by(&:starts_at)
    end
  end
end
