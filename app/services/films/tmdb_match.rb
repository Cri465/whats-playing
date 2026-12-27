module Films
  # Decides which TMDB film, if any, a local film is. Clear: one candidate agrees on
  # title, year and runtime (and year or runtime was actually compared), or only one
  # of those that do has exactly our runtime. Borderline:
  # candidates look alike but can't be told apart; an admin decides. None: nothing alike.
  # A stage broadcast is never clear: TMDB is full of other productions of the same show.
  # Saves nothing.
  class TmdbMatch
    Result = Data.define(:outcome, :movie, :candidates)

    DETAILS_LIMIT = 5
    CANDIDATE_LIMIT = 3
    YEAR_TOLERANCE = 1
    RUNTIME_TOLERANCE = 10
    SIMILARITY_THRESHOLD = Films::Matcher::SIMILARITY_THRESHOLD

    def self.call(film, client:) = new(film, client: client).call

    def initialize(film, client:)
      @film = film
      @client = client
    end

    def call
      movies = @client.search(title: @film.title, year: @film.year)
                      .first(DETAILS_LIMIT)
                      .then { |results| results.any? { title_agrees?(_1) } || @film.year.nil? ? results : yearless_results }
                      .map { @client.movie(_1.id) }

      agreeing = movies.select { title_agrees?(_1) }
      survivors = agreeing.select { year_agrees?(_1) && runtime_agrees?(_1) && compared?(_1) }
      survivors = survivors.select { same_runtime?(_1) } if survivors.many?
      return Result.new(outcome: :clear, movie: survivors.first, candidates: []) if survivors.one? && !@film.stage_broadcast?

      candidates = (agreeing + (movies - agreeing).select { close?(_1) }).first(CANDIDATE_LIMIT)
      return Result.new(outcome: :none, movie: nil, candidates: []) if candidates.empty?

      Result.new(outcome: :borderline, movie: nil, candidates: candidates)
    end

    private

    def yearless_results = @client.search(title: @film.title).first(DETAILS_LIMIT)

    def title_agrees?(candidate)
      [ candidate.title, candidate.original_title ].any? { normalize(_1) == @film.normalized_title }
    end

    def year_agrees?(movie)
      @film.year.nil? || movie.year.nil? || (@film.year - movie.year).abs <= YEAR_TOLERANCE
    end

    def runtime_agrees?(movie)
      @film.runtime_minutes.nil? || movie.runtime.nil? || (@film.runtime_minutes - movie.runtime).abs <= RUNTIME_TOLERANCE
    end

    def same_runtime?(movie)
      @film.runtime_minutes.present? && @film.runtime_minutes == movie.runtime
    end

    def compared?(movie)
      (@film.year && movie.year) || (@film.runtime_minutes && movie.runtime) ? true : false
    end

    def close?(movie)
      [ movie.title, movie.original_title ].uniq.any? { similarity(normalize(_1)) >= SIMILARITY_THRESHOLD }
    end

    def similarity(title)
      Film.connection.select_value(Film.sanitize_sql_array([ "SELECT similarity(?, ?)", title, @film.normalized_title ])).to_f
    end

    def normalize(title) = TitleNormalizer.call(title.to_s).title
  end
end
