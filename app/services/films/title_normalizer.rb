module Films
  # Turns a raw chain-site title into a stable match key, a release year when
  # one is given explicitly, and the list of decorations it removed.
  #
  # The decorations are the point. "4K restoration", "70mm" and "Q&A" are how
  # the application knows a screening is special, so they are returned rather
  # than discarded. See Films::KindInference.
  module TitleNormalizer
    Result = Data.define(:title, :year, :tokens)

    # Earlier entries win, so more specific patterns must precede the general
    # ones they contain ("4K restoration" before "4K").
    DECORATIONS = [
      [ /\b4k\s+restorations?\b/,                       "4K restoration" ],
      [ /\b4k\b/,                                       "4K" ],
      [ /\bremastered\b/,                               "remastered" ],
      [ /\b\d+(?:st|nd|rd|th)\s+anniversary\b/,         "anniversary" ],
      [ /\banniversar(?:y|ies)\b/,                      "anniversary" ],
      [ /\bre-?releases?\b/,                            "re-release" ],
      [ /\bdirector'?s\s+cut\b/,                        "director's cut" ],
      [ /\bextended\s+edition\b/,                       "extended edition" ],
      [ /\b(?:in\s+)?70\s*mm\b/,                        "70mm" ],
      [ /\b(?:in\s+)?imax\b/,                           "IMAX" ],
      [ /\b(?:in\s+)?dolby(?:\s+atmos)?\b/,             "Dolby" ],
      [ /\bsingle\s+screenings?\b/,                     "single screening" ],
      [ /\bsubtitled\b/,                                "subtitled" ],
      [ /\brelaxed\s+screenings?\b/,                    "relaxed screening" ],
      [ /\bparent\s*(?:&|and)\s*baby\b/,                "parent & baby" ],
      [ /\bq\s*&\s*a\b/,                                "Q&A" ],
      [ /\bpreviews?\b/,                                "preview" ],
      [ /\bscreenings?\b/,                              nil ],
      [ /[+\-–—:,]\s*with\s+.+\z/,                      nil ]
    ].freeze

    LEADING_ARTICLE = /\A(?:the|a|an)\s+/
    PLAUSIBLE_YEARS = (1888..(Date.current.year + 2))

    class << self
      def call(raw_title)
        working = raw_title.to_s.downcase
        year, working = extract_year(working)
        tokens, working = extract_tokens(working)

        Result.new(title: finalize(working), year: year, tokens: tokens)
      end

      private

      # Only a bracketed year is trusted. A bare four-digit number is far more
      # likely to be the title itself ("1917", "2001: A Space Odyssey").
      def extract_year(working)
        found = nil

        stripped = working.gsub(/[\(\[]\s*((?:18|19|20)\d{2})\s*[\)\]]/) do
          candidate = Regexp.last_match(1).to_i
          if found.nil? && PLAUSIBLE_YEARS.cover?(candidate)
            found = candidate
            " "
          else
            Regexp.last_match(0)
          end
        end

        [ found, stripped ]
      end

      def extract_tokens(working)
        tokens = []

        DECORATIONS.each do |pattern, name|
          next unless working.match?(pattern)

          tokens << name if name
          working = working.gsub(pattern, " ")
        end

        # If Q&A was recognised, also strip trailing "with <names>" even without separator
        if tokens.include?("Q&A")
          working = working.gsub(/\bwith\s+.+\z/, " ")
        end

        [ tokens.uniq, working ]
      end

      def finalize(working)
        working
          .gsub(/[^a-z0-9]+/, " ")
          .squeeze(" ")
          .strip
          .sub(LEADING_ARTICLE, "")
          .strip
      end
    end
  end
end
