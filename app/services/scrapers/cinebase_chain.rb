module Scrapers
  # Translates a cinebase chain gem's performances into ShowingData, for every
  # chain the gems cover. Each chain's own quirks stay in its gem.
  class CinebaseChain < Base
    FORMATS = {
      "imax" => "IMAX",
      "isense" => "iSense",
      "dolby" => "Dolby",
      "xl" => "XL",
      "epic" => "EPIC",
      "superscreen" => "Superscreen",
      "4dx" => "4DX",
      "screenx" => "ScreenX",
      "xplus" => "XPlus",
      "subtitled" => "subtitled",
      "subbed" => "subtitled",
      "audio_described" => "audio described",
      "autism_friendly" => "relaxed screening",
      "autism-friendly" => "relaxed screening",
      "relaxed" => "relaxed screening",
      "baby" => "parent & baby",
      "35mm" => "35mm",
      "70mm" => "70mm"
    }.freeze

    def initialize(chain:, gem: chain.gem, performances: gem.namespace::Performance, cinemas: gem.namespace::Cinema)
      super(chain: chain)
      @gem = gem
      @performances = performances
      @cinemas = cinemas
    end

    # Dates are business dates, so a showing after midnight sits on the
    # previous day: ask from the day before and keep only London dates in range.
    def fetch_showings(cinemas, from:, to:)
      return [] if cinemas.empty?

      @gem.token.call
      cinemas.flat_map do |cinema|
        @performances.at(cinema.site_slug, from: from - 1, to: to)
                     .select { |performance| (from..to).cover?(performance.starting_at.in_time_zone.to_date) }
                     .map { |performance| showing_data(performance, cinema) }
      end
    end

    def listings_url(cinema)
      cinema.listings_url.presence || @cinemas.new(cinema.site_slug).url
    end

    private

    def showing_data(performance, cinema)
      ShowingData.new(
        cinema_site_slug: cinema.site_slug,
        raw_title: performance.title,
        starts_at: performance.starting_at,
        film_starts_at: performance.film_starting_at,
        screen_name: performance.screen_name.to_s,
        formats: formats(performance),
        booking_url: performance.booking_url,
        external_id: performance.showtime_id,
        film: film_data(performance),
        premium_screen: performance.premium_screen?
      )
    end

    def formats(performance)
      badges = performance.variant.filter_map { |variant| FORMATS[variant] }
      badges << "3D" if performance.dimension == "3d"
      badges.uniq
    end

    def film_data(performance)
      FilmData.new(
        title: performance.film_name,
        year: performance.film_year,
        release_date: performance.release_date,
        runtime_minutes: performance.runtime_minutes,
        certificate: performance.certificate,
        synopsis: performance.synopsis,
        poster_url: performance.poster_url,
        identifiers: { @gem.film_scheme => performance.film_id, "moviexchange" => performance.moviexchange_id }.compact
      )
    end
  end
end
