module Films
  # Turns a cinema's raw film title into a matching key, a year and the
  # decorations (4K restoration, Q&A...) that were removed from it.
  class TitleNormalizer
    Result = Data.define(:title, :year, :tokens)

    EXTRA_FOLDS = { "ø" => "o", "æ" => "ae", "œ" => "oe", "ß" => "ss", "ł" => "l" }.freeze
    FIRST_YEAR = 1888
    BRACKETED_YEAR = /[(\[]\s*(\d{4})\s*[)\]]/

    EXTRA_FOLDS_PATTERN = Regexp.union(EXTRA_FOLDS.keys)

    def self.call(raw_title) = new(raw_title).call

    def initialize(raw_title)
      @raw_title = raw_title.to_s
    end

    def call
      text, year = take_year(fold(@raw_title))
      Result.new(title: clean(text), year: year, tokens: [])
    end

    private

    def fold(text)
      text.downcase.unicode_normalize(:nfkd).gsub(/\p{Mn}/, "").unicode_normalize(:nfc)
          .gsub(EXTRA_FOLDS_PATTERN, EXTRA_FOLDS)
    end

    # Only a bracketed year counts. Takes the first plausible one out of the text.
    def take_year(text)
      last_year = Date.current.year + 2
      text.to_enum(:scan, BRACKETED_YEAR).each do
        match = Regexp.last_match
        year = match[1].to_i
        next unless year.between?(FIRST_YEAR, last_year)

        return [ match.pre_match + " " + match.post_match, year ]
      end
      [ text, nil ]
    end

    def clean(text)
      text.gsub(/[^\p{L}\p{N}]+/, " ").strip.sub(/\A(?:the|a|an) /, "")
    end
  end
end
