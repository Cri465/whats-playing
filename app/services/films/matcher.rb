module Films
  # Finds the film a cinema's raw title refers to, or none when it can't be sure.
  # A wrong match is worse than no match, so every ambiguity gives none.
  class Matcher
    Result = Data.define(:film, :normalized, :film_alias)

    def self.call(raw_title:, chain:) = new(raw_title: raw_title, chain: chain).call

    def initialize(raw_title:, chain:)
      @raw_title = raw_title
      @chain = chain
    end

    def call
      normalized = TitleNormalizer.call(@raw_title)
      return Result.new(film: nil, normalized: normalized, film_alias: nil) if normalized.title.empty?

      film_alias = FilmAlias.find_by(source_chain: @chain, raw_title: @raw_title)
      return Result.new(film: film_alias.film, normalized: normalized, film_alias: film_alias) if film_alias&.film

      film = find_exact(normalized)
      Result.new(film: film, normalized: normalized, film_alias: record(film_alias, film))
    end

    private

    # Saves the outcome on this chain's alias for the title: matched, or still unmatched to retry later.
    def record(film_alias, film)
      film_alias ||= FilmAlias.new(source_chain: @chain, raw_title: @raw_title)
      film_alias.film = film
      film_alias.confidence = film ? 1.0 : 0
      film_alias.save!
      film_alias
    rescue ActiveRecord::RecordNotUnique
      # A concurrent run recorded this title first.
      film_alias = FilmAlias.find_by!(source_chain: @chain, raw_title: @raw_title)
      film_alias.update!(film: film, confidence: film ? 1.0 : 0) if film && film_alias.film.nil?
      film_alias
    end

    def find_exact(normalized)
      with_title = Film.where(normalized_title: normalized.title)
      return with_title.find_by(year: normalized.year) if normalized.year && with_title.exists?(year: normalized.year)

      # A title that names a year can only fall back to a film whose year is unknown.
      candidates = normalized.year ? with_title.where(year: nil) : with_title
      candidates.limit(2).to_a.then { |films| films.first if films.one? }
    end
  end
end
