module Releases
  # Finds the release a showing date belongs to, or starts one. The gap limits
  # silence between showings, not how long a run can be. Works on the film's
  # loaded releases, so resolving many dates for one Film object reads them once.
  class Resolver
    GAP_DAYS = 21

    def self.call(film:, kind:, date:) = new(film, kind, date).call

    # Whether the film has a release of this kind that a showing on this date would reuse.
    def self.within_reach?(film:, kind:, date:) = new(film, kind, date).within_reach?

    def within_reach? = candidates.any?

    def initialize(film, kind, date)
      @film = film
      @kind = kind
      @date = date
    end

    def call
      raise ArgumentError, "unknown release kind: #{@kind.inspect}" unless Release::KINDS.include?(@kind)

      release = nearest
      return @film.releases.create!(kind: @kind, starts_on: @date, ends_on: @date) unless release

      release.starts_on = [ release.starts_on, @date ].min
      release.ends_on = [ release.ends_on, @date ].max
      release.save! if release.changed?
      release
    end

    private

    # Nearest by days outside its window (0 inside it), then the earlier start.
    def nearest
      candidates.min_by { |release| [ distance(release), release.starts_on, release.id ] }
    end

    def candidates
      @film.releases.select do |release|
        release.kind == @kind && release.starts_on <= @date + GAP_DAYS && release.ends_on >= @date - GAP_DAYS
      end
    end

    def distance(release)
      return 0 if release.covers?(@date)

      [ (release.starts_on - @date).abs, (@date - release.ends_on).abs ].min
    end
  end
end
