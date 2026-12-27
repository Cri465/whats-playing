module Films
  # Finds the film a cinema's raw title refers to, or none when it can't be sure.
  # A wrong match is worse than no match, so every ambiguity gives none.
  # Order: a film holding one of the listing's ids; this chain's alias for the raw
  # title; an exact normalized title (and year); a close title; and last, when the
  # listing carries film data, a new film from it. The outcome is saved as the
  # chain's alias, with the listing's poster, and its ids are attached to the film found.
  class Matcher
    Result = Data.define(:film, :normalized, :film_alias)

    SIMILARITY_THRESHOLD = 0.85
    ROMAN_NUMERALS = %w[i ii iii iv v vi vii viii ix x xi xii xiii xiv xv xvi xvii xviii xix xx].each_with_index.to_h { |n, i| [ n, i + 1 ] }
    NUMBER_WORDS = %w[one two three four five six seven eight nine ten].each_with_index.to_h { |n, i| [ n, i + 1 ] }
    NUMBER_VALUES = ROMAN_NUMERALS.merge(NUMBER_WORDS).freeze

    def self.call(raw_title:, chain:, film_data: nil) = new(raw_title: raw_title, chain: chain, film_data: film_data).call

    def initialize(raw_title:, chain:, film_data: nil)
      @raw_title = raw_title
      @chain = chain
      @film_data = film_data
    end

    def call = match.tap { |result| save_poster(result.film_alias) }

    private

    def match
      normalized = TitleNormalizer.call(@raw_title)
      return Result.new(film: nil, normalized: normalized, film_alias: nil) if normalized.title.empty?

      film_alias = FilmAlias.find_by(source_chain: @chain, raw_title: @raw_title)
      if (film = find_by_identifiers)
        attach_identifiers(film)
        return Result.new(film: film, normalized: normalized, film_alias: record(film_alias, film, 1.0))
      end

      if film_alias&.film
        attach_identifiers(film_alias.film)
        return Result.new(film: film_alias.film, normalized: normalized, film_alias: film_alias)
      end

      searched = normalized.with(year: normalized.year || listing_year)
      film, confidence = find_exact(searched)&.then { |exact| [ exact, 1.0 ] } || find_similar(searched) || create_film&.then { |created| [ created, 1.0 ] } || [ nil, 0 ]
      attach_identifiers(film) if film
      Result.new(film: film, normalized: normalized, film_alias: record(film_alias, film, confidence))
    end

    # The listing's poster, kept with the chain's title. A listing without one leaves what's there.
    def save_poster(film_alias)
      film_alias.update!(poster_url: @film_data.poster_url) if film_alias && @film_data&.poster_url.present?
    end

    # The film holding one of the listing's ids, checked in the listing's own order: the scraper puts the chain's own id first, as the most specific.
    def find_by_identifiers
      ids = @film_data&.identifiers
      return if ids.blank?

      ids.each do |scheme, value|
        next unless FilmIdentifier::SCHEMES.include?(scheme) && value.present?

        found = FilmIdentifier.find_by(scheme: scheme, value: value)
        return found.film if found
      end
      nil
    end

    # The year the listing gives its film, for titles that name none. Never the release date: re-releases shift it.
    def listing_year
      return unless @film_data

      (TitleNormalizer.call(@film_data.title).year if @film_data.title.present?) || @film_data.year
    end

    # The film of the listing's own title and year if there is one, else a new film from its data;
    # none when it has no title or the create fails.
    # The year is the title's, else the listing's own, else blank for a later lookup to fill. Never the release date: a re-release's is wrong.
    # A savepoint keeps a failed create from poisoning the import's transaction.
    # Without a year, the only film of that title is reused; films sharing it are ambiguous and give none.
    def create_film
      return if @film_data.nil? || @film_data.title.blank?

      title = TitleNormalizer.call(@film_data.title)
      year = title.year || @film_data.year
      if year.nil?
        # No year to tell films apart: the only film of the cleaned title is the one; several are ambiguous.
        same_title = Film.where(normalized_title: title.title).limit(2).to_a
        return same_title.first if same_title.one?
        return if same_title.any?
      end

      # The listing's raw title may carry a suffix ("3D", "(Tamil)") that its cleaned title lacks.
      if year
        existing = Film.where(normalized_title: title.title, year: year).limit(2).to_a
        return existing.first if existing.one?
        return if existing.any?
      end

      Film.transaction(requires_new: true) do
        Film.create!(title: @film_data.title, year: year,
                     runtime_minutes: @film_data.runtime_minutes, certificate: @film_data.certificate, synopsis: @film_data.synopsis)
      end
    rescue ActiveRecord::RecordInvalid, ActiveRecord::RecordNotUnique
      nil
    end

    # Adds the listing's ids that no film holds yet. One held by another film stays there.
    def attach_identifiers(film)
      (@film_data&.identifiers || {}).each do |scheme, value|
        film.transaction(requires_new: true) { film.identifiers.create!(scheme: scheme, value: value) }
      rescue ActiveRecord::RecordNotUnique, ActiveRecord::RecordInvalid
        # Another film, or a concurrent run, holds it.
      end
    end

    def find_exact(normalized)
      with_title = Film.where(normalized_title: normalized.title)
      if normalized.year && with_title.exists?(year: normalized.year)
        # Verified films can share a title and year; several are ambiguous.
        same_year = with_title.where(year: normalized.year).limit(2).to_a
        return same_year.first if same_year.one?
        return
      end

      candidates = compatible_year(with_title, normalized.year)
      candidates.limit(2).to_a.then { |films| films.first if films.one? }
    end

    # The best film scoring at least the threshold with the same numbers, and its score.
    # Two films sharing the best score give none.
    def find_similar(normalized)
      scored = compatible_year(Film, normalized.year)
               .where("normalized_title % ?", normalized.title)
               .where("similarity(normalized_title, ?) >= ?", normalized.title, SIMILARITY_THRESHOLD)
               .pluck(Arel.sql("films.id"), Arel.sql(Film.sanitize_sql_array([ "similarity(normalized_title, ?)", normalized.title ])), :normalized_title)
               .select { |_id, _score, title| numbers(title) == numbers(normalized.title) && same_words?(title, normalized.title) }
               .sort_by { |_id, score, _title| -score }
      best, runner_up = scored.first(2)
      return if best.nil? || (runner_up && runner_up[1] == best[1])

      [ Film.find(best[0]), best[1] ]
    end

    # A title that names a year can only match a film of that year, or of unknown year.
    def compatible_year(films, year)
      year ? films.where(year: [ nil, year ]) : films
    end

    # Trigram similarity ignores repeated and reordered words, so compare the words:
    # as many of them, and not just the same ones in another order.
    def same_words?(title, other)
      words, other_words = title.split, other.split
      words.size == other_words.size && (words == other_words || words.sort != other_words.sort)
    end

    # The numbers in a title by value, so "ii", "2" and "two" agree.
    def numbers(title)
      title.split.filter_map { |word| word.match?(/\A\d+\z/) ? word.to_i : NUMBER_VALUES[word] }
    end

    # Saves the outcome on this chain's alias for the title: matched, or still unmatched to retry later.
    def record(film_alias, film, confidence)
      film_alias ||= FilmAlias.new(source_chain: @chain, raw_title: @raw_title)
      film_alias.film = film
      film_alias.confidence = confidence
      film_alias.save!
      film_alias
    rescue ActiveRecord::RecordNotUnique
      # A concurrent run recorded this title first.
      film_alias = FilmAlias.find_by!(source_chain: @chain, raw_title: @raw_title)
      film_alias.update!(film: film, confidence: confidence) if film && film_alias.film.nil?
      film_alias
    end
  end
end
