module Tmdb
  class Client
    BASE_URL = "https://api.themoviedb.org/3".freeze
    MAX_RESULTS = 20
    MAX_RETRY_AFTER = 10
    CERTIFICATE_TYPE_ORDER = [ 3, 2 ].freeze

    def initialize(token:, sleeper: ->(seconds) { sleep(seconds) })
      @sleeper = sleeper
      @connection = Faraday.new(url: BASE_URL, headers: { "Authorization" => "Bearer #{token}" }) do |f|
        f.response :json, content_type: /\bjson/
        f.options.open_timeout = 10
        f.options.timeout = 10
      end
    end

    def search(title:, year: nil)
      params = { query: title, include_adult: false }
      params[:year] = year if year
      results = get("search/movie", params).fetch("results", [])
      results.first(MAX_RESULTS).map do |r|
        SearchResult.new(id: r["id"], title: r["title"], original_title: r["original_title"],
          release_date: parse_date(r["release_date"]), poster_path: r["poster_path"])
      end
    end

    def movie(id)
      body = get("movie/#{id}", { append_to_response: "release_dates" })
      Movie.new(id: body["id"], title: body["title"], original_title: body["original_title"],
        release_date: parse_date(body["release_date"]), runtime: (body["runtime"].to_i if body["runtime"].to_i.positive?),
        overview: body["overview"].presence, certificate: certificate(body),
        poster_path: body["poster_path"])
    end

    private

    def get(path, params, retried: false)
      response = @connection.get(path, params)

      case response.status
      when 200..299 then response.body.is_a?(Hash) ? response.body : raise(Error, "Unexpected TMDB response")
      when 401 then raise Unauthorized, "TMDB rejected the token"
      when 429
        raise Error, "TMDB rate limit exceeded" if retried

        @sleeper.call(response.headers["Retry-After"].to_i.clamp(0, MAX_RETRY_AFTER))
        get(path, params, retried: true)
      else raise Error, "TMDB responded #{response.status}"
      end
    rescue Faraday::TimeoutError, Faraday::ConnectionFailed, Faraday::ParsingError => e
      raise Error, "#{e.class}: #{e.message}"
    end

    def parse_date(value)
      Date.iso8601(value) if value.present?
    rescue Date::Error
      nil
    end

    def certificate(body)
      gb = body.dig("release_dates", "results")&.find { |r| r["iso_3166_1"] == "GB" }
      dates = gb ? gb["release_dates"] : []
      CERTIFICATE_TYPE_ORDER.each do |type|
        found = dates.find { |d| d["type"] == type && d["certification"].present? }
        return found["certification"] if found
      end
      dates.map { |d| d["certification"].presence }.compact.first
    end
  end
end
