module Films
  # Resolves a raw chain-site title to a Film, recording what it learned in
  # FilmAlias so the expensive steps run once per distinct string.
  #
  # Deliberately not embeddings: film titles are short proper nouns, and the
  # pairs that must stay apart ("Alien" / "Aliens" / "Alien 3") are the ones a
  # semantic model scores as near-identical. String similarity is both cheaper
  # and more correct here.
  class Matcher
    TRIGRAM_THRESHOLD = 0.85

    Result = Data.define(:film, :normalized, :film_alias)

    def self.call(...) = new(...).call

    def initialize(raw_title:, chain:)
      @raw_title = raw_title.to_s
      @chain = chain
    end

    def call
      return Result.new(film: nil, normalized: normalized, film_alias: nil) if raw_title.blank?

      existing = existing_alias
      return Result.new(film: existing.film, normalized: normalized, film_alias: existing) if existing&.film

      film, confidence = resolve
      Result.new(film: film, normalized: normalized, film_alias: record_alias(existing, film, confidence))
    end

    private

    attr_reader :raw_title, :chain

    def normalized
      @normalized ||= Films::TitleNormalizer.call(raw_title)
    end

    def existing_alias
      FilmAlias.find_by(raw_title: raw_title, source_chain: chain)
    end

    # Returns [film_or_nil, confidence]
    def resolve
      return [ nil, 0.0 ] if normalized.title.blank?

      if (film = match_on_title_and_year)
        [ film, 1.0 ]
      elsif (film = match_on_title_alone)
        [ film, 1.0 ]
      else
        match_on_similarity
      end
    end

    def match_on_title_and_year
      return nil if normalized.year.nil?

      Film.find_by(normalized_title: normalized.title, year: normalized.year)
    end

    # Only safe when the title is unambiguous. Two films sharing a normalized
    # title must not be guessed between.
    def match_on_title_alone
      candidates = Film.where(normalized_title: normalized.title).limit(2).to_a
      candidates.size == 1 ? candidates.first : nil
    end

    def match_on_similarity
      row = Film
        .select(:id, Arel.sql("similarity(normalized_title, #{Film.connection.quote(normalized.title)}) AS score"))
        .where("normalized_title != ?", normalized.title)
        .where("similarity(normalized_title, ?) >= ?", normalized.title, TRIGRAM_THRESHOLD)
        .order(Arel.sql("score DESC"))
        .first

      return [ nil, 0.0 ] if row.nil?

      [ Film.find(row.id), row.score.to_f.round(3) ]
    end

    def record_alias(existing, film, confidence)
      record = existing || FilmAlias.new(raw_title: raw_title, source_chain: chain)
      record.film = film
      record.confidence = confidence
      record.save!
      record
    end
  end
end
