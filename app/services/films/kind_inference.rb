module Films
  # Picks a release kind from the decorations on a showing's title. First match wins.
  # Formats such as 70mm never decide it, and nothing infers "limited".
  class KindInference
    SPECIAL = [ "Q&A", "relaxed screening", "parent & baby", "single screening" ].freeze
    PREVIEW = [ "preview" ].freeze
    RE_RELEASE = [ "4K restoration", "remastered", "anniversary", "re-release", "director's cut", "extended edition" ].freeze

    def self.call(film:, tokens:, showing_date:) = new(film, tokens, showing_date).call

    def initialize(film, tokens, showing_date)
      @film = film
      @tokens = tokens
      @showing_date = showing_date
    end

    def call
      if @tokens.intersect?(SPECIAL) then "special"
      elsif @tokens.intersect?(PREVIEW) then "preview"
      elsif @tokens.intersect?(RE_RELEASE) || old_film? then "re_release"
      else "wide"
      end
    end

    private

    def old_film? = @film.year.present? && @film.year <= @showing_date.year - 2
  end
end
