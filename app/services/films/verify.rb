module Films
  # Makes a film a TMDB film: sets its tmdb id and fills in what TMDB knows. When another
  # film already holds that id, the film merges into it. Returns the surviving film.
  class Verify
    # The film was verified by someone else since it was loaded.
    class AlreadyVerified < StandardError; end

    def self.call(film, movie) = new(film, movie).call

    def initialize(film, movie)
      @film = film
      @movie = movie
    end

    def call
      Film.transaction do
        @film.lock!
        raise AlreadyVerified, "Film #{@film.id} is already verified" if @film.verified?

        film = survivor
        film.update!(
          tmdb_id: @movie.id.to_s,
          title: @movie.title,
          year: @movie.year || film.year,
          runtime_minutes: @movie.runtime || film.runtime_minutes,
          certificate: @movie.certificate || film.certificate,
          synopsis: @movie.overview || film.synopsis,
          poster_path: @movie.poster_path || film.poster_path,
          tmdb_checked_at: Time.current
        )
        badge_re_releases(film)
        film.candidates.delete_all
        film
      end
    rescue ActiveRecord::RecordInvalid => e
      # Another film took the tmdb id after the lookup above: let the job retry and merge.
      raise unless e.record.errors.of_kind?(:tmdb_id, :taken)

      raise ActiveRecord::RecordNotUnique, e.message
    end

    private

    # Films::KindInference's age rule, applied on every verification so releases a merge
    # moved in are covered too.
    def badge_re_releases(film)
      return unless film.year

      film.releases.where(kind: "wide").where(starts_on: Date.new(film.year + 2, 1, 1)..).update_all(kind: "re_release")
    end

    def survivor
      existing = Film.where.not(id: @film.id).find_by(tmdb_id: @movie.id.to_s)
      existing ? Merge.call(from: @film, into: existing) : @film
    end
  end
end
