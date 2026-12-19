module Films
  # Turns a cinema's raw film title into a matching key, a year and the
  # decorations (4K restoration, Q&A...) that were removed from it.
  class TitleNormalizer
    Result = Data.define(:title, :year, :tokens)

    EXTRA_FOLDS = { "ø" => "o", "æ" => "ae", "œ" => "oe", "ß" => "ss", "ł" => "l" }.freeze
    FIRST_YEAR = 1888
    BRACKETED_YEAR = /[(\[]\s*(\d{4})\s*[)\]]/

    IN = /(?:in\s+)?/
    # What may follow a bare "preview" or "anniversary" without it being part of
    # a title: another decoration or "screening(s)".
    FOLLOWER = /(?:4k|remastered|re[\s-]?release|director['\u2019]?s\s+cut|extended\s+edition|70\s?mm|imax|dolby|
      single\s+screening|subtitled|relaxed\s+screening|parent\s*(?:&|and)\s*baby|q\s*&\s*a|
      anniversary|preview|screenings?|in\s+(?:4k|70\s?mm|imax|dolby))(?![\p{L}\p{N}])/x
    # Not followed by another title word.
    ENDS_DECORATION = /(?!\s+(?!#{FOLLOWER})[\p{L}\p{N}])/
    # In the order tokens are returned. A specific decoration comes before any
    # general one it contains, because each match is removed before the next.
    DECORATIONS = {
      "4K restoration" => /#{IN}4k\s+restoration/,
      "4K" => /#{IN}4k/,
      "remastered" => /remastered/,
      "anniversary" => /(?:\d+(?:st|nd|rd|th)\s+anniversary|anniversary#{ENDS_DECORATION})/,
      "re-release" => /re[\s-]?release/,
      "director's cut" => /director['\u2019]?s\s+cut/,
      "extended edition" => /extended\s+edition/,
      "70mm" => /#{IN}70\s?mm/,
      "IMAX" => /#{IN}imax/,
      "Dolby" => /#{IN}dolby(?:\s+atmos)?/,
      "single screening" => /single\s+screening/,
      "subtitled" => /subtitled/,
      "relaxed screening" => /relaxed\s+screening/,
      "parent & baby" => /parent\s*(?:&|and)\s*baby/,
      "Q&A" => /q\s*&\s*a/,
      "preview" => /preview#{ENDS_DECORATION}/
    }.transform_values { |pattern| /(?<![\p{L}\p{N}])#{pattern}(?![\p{L}\p{N}])/ }.freeze
    # "with ..." to the end, only straight after a separator: "Gone with the Wind" stays whole.
    GUEST_LIST = /[+\-\u2013\u2014:,]\s*with(?![\p{L}\p{N}]).*\z/m
    ARTICLES = %w[the a an].freeze
    SCREENING = /(?<![\p{L}\p{N}])screenings?(?![\p{L}\p{N}])/

    EXTRA_FOLDS_PATTERN = Regexp.union(EXTRA_FOLDS.keys)

    def self.call(raw_title) = new(raw_title).call

    def initialize(raw_title)
      @raw_title = raw_title.to_s
    end

    def call
      text, year = take_year(fold(@raw_title))
      stripped, tokens = take_decorations(text)
      title = clean(stripped)
      # A title that is nothing but decorations ("Anniversary") keeps them.
      title, tokens = clean(text), [] if title.empty? || ARTICLES.include?(title)
      Result.new(title: title, year: year, tokens: tokens)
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

    def take_decorations(text)
      tokens = []
      DECORATIONS.each do |token, pattern|
        next unless text.match?(pattern)

        tokens << token
        # A "+" marks where a Q&A was, so a guest list after it can be told apart.
        text = text.gsub(pattern, token == "Q&A" ? " + " : " ")
      end
      [ text.gsub(SCREENING, " ").sub(GUEST_LIST, " "), tokens ]
    end

    def clean(text)
      text.gsub(/[^\p{L}\p{N}]+/, " ").strip.sub(/\A(?:the|a|an) /, "")
    end
  end
end
