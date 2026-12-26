module Films
  # Copies what TMDB now says about a film onto it, keeping our values where TMDB has none.
  class RefreshDetails
    def self.call(film, movie) = film.update!(attributes(film, movie))

    def self.attributes(film, movie)
      {
        title: movie.title,
        year: movie.year || film.year,
        runtime_minutes: movie.runtime || film.runtime_minutes,
        certificate: movie.certificate || film.certificate,
        synopsis: movie.overview || film.synopsis,
        poster_path: movie.poster_path || film.poster_path,
        tmdb_checked_at: Time.current
      }
    end
  end
end
