module Films
  # Makes a film a TMDB film: sets its tmdb id and fills in what TMDB knows. When another
  # film already holds that id, the film merges into it. Returns the surviving film.
  class Verify
    def self.call(film, movie) = new(film, movie).call

    def initialize(film, movie)
      @film = film
      @movie = movie
    end

    def call
      Film.transaction do
        film = survivor
        film.update!(
          tmdb_id: @movie.id.to_s,
          title: @movie.title,
          year: @movie.year || film.year,
          runtime_minutes: @movie.runtime || film.runtime_minutes,
          certificate: @movie.certificate || film.certificate,
          synopsis: @movie.overview || film.synopsis,
          tmdb_checked_at: Time.current
        )
        film.candidates.delete_all
        film
      end
    end

    private

    def survivor
      existing = Film.where.not(id: @film.id).find_by(tmdb_id: @movie.id.to_s)
      existing ? Merge.call(from: @film, into: existing) : @film
    end
  end
end
