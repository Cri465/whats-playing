module Releases
  # Groups showings into theatrical engagements.
  #
  # Keyed on (film, kind) so a film's ordinary week and its one 70mm screening
  # are separate, filterable engagements. Separated in time by GAP_DAYS, which
  # bounds the *silence between consecutive showings* — not an engagement's
  # length. A six-month run with weekly showings never trips it; a re-release
  # three years after the last one always does.
  class Resolver
    GAP_DAYS = 21

    def self.call(film:, kind:, date:)
      raise ArgumentError, "unknown kind: #{kind.inspect}" unless Release::KINDS.include?(kind)

      new(film: film, kind: kind, date: date).call
    end

    def initialize(film:, kind:, date:)
      @film = film
      @kind = kind
      @date = date.to_date
    end

    def call
      release = nearest_adjacent_release
      return create_release if release.nil?

      widen(release)
    end

    private

    attr_reader :film, :kind, :date

    def nearest_adjacent_release
      film.releases
          .of_kind(kind)
          .where(starts_on: ..(date + GAP_DAYS))
          .where(ends_on: (date - GAP_DAYS)..)
          .min_by { |release| distance_from(release) }
    end

    # Zero when the date falls inside the window, otherwise days to the nearer
    # edge. Used to pick between two candidates that both qualify.
    def distance_from(release)
      return 0 if release.covers?(date)

      [ (release.starts_on - date).to_i.abs, (release.ends_on - date).to_i.abs ].min
    end

    def create_release
      film.releases.create!(kind: kind, starts_on: date, ends_on: date)
    end

    def widen(release)
      release.starts_on = date if date < release.starts_on
      release.ends_on = date if date > release.ends_on
      release.save! if release.changed?
      release
    end
  end
end
