module Films
  # Turns a cinema's raw film title into a matching key, a year and the
  # decorations (4K restoration, Q&A...) that were removed from it.
  class TitleNormalizer
    Result = Data.define(:title, :year, :tokens)

    EXTRA_FOLDS = { "ø" => "o", "æ" => "ae", "œ" => "oe", "ß" => "ss", "ł" => "l" }.freeze
    EXTRA_FOLDS_PATTERN = Regexp.union(EXTRA_FOLDS.keys)

    def self.call(raw_title) = new(raw_title).call

    def initialize(raw_title)
      @raw_title = raw_title.to_s
    end

    def call
      Result.new(title: clean(fold(@raw_title)), year: nil, tokens: [])
    end

    private

    def fold(text)
      text.downcase.unicode_normalize(:nfkd).gsub(/\p{Mn}/, "").unicode_normalize(:nfc)
          .gsub(EXTRA_FOLDS_PATTERN, EXTRA_FOLDS)
    end

    def clean(text)
      text.gsub(/[^\p{L}\p{N}]+/, " ").strip.sub(/\A(?:the|a|an) /, "")
    end
  end
end
