module Films
  # Decides which kind of theatrical engagement a showing belongs to.
  #
  # Tokens, where present, are the strongest signal: a site that says "4K
  # Restoration" has told us outright. Where a site says nothing, the film's
  # own age is the fallback — a 1958 film screening in 2026 is a re-release
  # however the listing was worded.
  module KindInference
    RE_RELEASE_AGE_YEARS = 2

    # First match wins, so the most specific intent is listed first. An event
    # is more informative than a restoration, which is more informative than a
    # format.
    TOKEN_KINDS = [
      [ [ "Q&A", "relaxed screening", "parent & baby", "single screening" ], "special" ],
      [ [ "preview" ],                                                      "preview" ],
      [ [ "4K restoration", "remastered", "anniversary", "re-release",
          "director's cut", "extended edition" ],                           "re_release" ]
    ].freeze

    def self.call(film:, tokens:, showing_date:)
      present = Array(tokens)

      TOKEN_KINDS.each do |names, kind|
        return kind if names.any? { |name| present.include?(name) }
      end

      return "re_release" if aged?(film, showing_date)

      "wide"
    end

    def self.aged?(film, showing_date)
      year = film&.year
      return false if year.nil?

      year <= (showing_date.year - RE_RELEASE_AGE_YEARS)
    end
    private_class_method :aged?
  end
end
