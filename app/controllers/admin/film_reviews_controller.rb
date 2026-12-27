module Admin
  class FilmReviewsController < ApplicationController
    before_action :require_admin

    def index
      @films = Film.awaiting_review
                   .includes(:candidates, film_aliases: :source_chain, releases: { showings: { cinema: :chain } })
                   .sort_by { |film| [ film.first_showing ? 0 : 1, film.first_showing&.starts_at.to_i ] }
      @first_showings = @films.index_with(&:first_showing)
    end

    def confirm
      film = Film.find_by(id: params[:id])
      candidate = film&.candidates&.pending&.find_by(tmdb_id: params[:tmdb_id].to_s)
      return no_longer_awaiting_review if film.nil? || film.verified? || candidate.nil?

      movie = Tmdb.client.movie(Integer(candidate.tmdb_id))
      survivor = film.confirm(movie)
      redirect_to admin_film_reviews_path, notice: "Verified as #{survivor.title} (#{survivor.year})"
    rescue Tmdb::Error, Tmdb::Unauthorized
      redirect_to admin_film_reviews_path, alert: "TMDB could not be reached, so nothing changed."
    rescue Films::Verify::AlreadyVerified, ActiveRecord::RecordNotUnique, ActiveRecord::RecordInvalid
      no_longer_awaiting_review
    end

    def dismiss
      film = Film.find_by(id: params[:id])
      return no_longer_awaiting_review if film.nil?

      film.dismiss_candidates
      redirect_to admin_film_reviews_path, notice: "#{film.title} left unverified."
    end

    private

    def no_longer_awaiting_review
      redirect_to admin_film_reviews_path, alert: "That film is no longer awaiting review."
    end

    def require_admin
      head :not_found unless current_user&.admin?
    end
  end
end
