module Admin
  class FilmReviewsController < ApplicationController
    before_action :require_admin

    def index
      @films = Film.awaiting_review
                   .includes(:candidates, releases: { showings: { cinema: :chain } })
                   .sort_by { |film| [ first_showing(film) ? 0 : 1, first_showing(film)&.starts_at.to_i ] }
      @first_showings = @films.index_with { |film| first_showing(film) }
    end

    def confirm
      film = Film.find(params[:id])
      candidate = film.candidates.pending.find_by(tmdb_id: params[:tmdb_id].to_s)
      if film.verified? || candidate.nil?
        redirect_to admin_film_reviews_path, alert: "That film is no longer awaiting review."
        return
      end

      movie = Tmdb.client.movie(Integer(candidate.tmdb_id))
      survivor = Films::Verify.call(film, movie)
      redirect_to admin_film_reviews_path, notice: "Verified as #{survivor.title} (#{survivor.year})"
    rescue Tmdb::Error, Tmdb::Unauthorized
      redirect_to admin_film_reviews_path, alert: "TMDB could not be reached, so nothing changed."
    end

    def dismiss
      film = Film.find(params[:id])
      film.candidates.pending.update_all(status: "rejected")
      redirect_to admin_film_reviews_path, notice: "#{film.title} left unverified."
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
