module Tmdb
  class Error < StandardError; end

  # Not an Error on purpose: a job retries Error but discards Unauthorized.
  class Unauthorized < StandardError; end

  class << self
    attr_writer :client, :token

    def token
      return @token if defined?(@token)

      Rails.application.credentials.dig(:tmdb, :read_access_token).presence
    end

    def configured?
      @client.present? || token.present?
    end

    def client
      return @client if @client

      raise Unauthorized, "No TMDB read access token configured" unless token

      Client.new(token:)
    end
  end
end
