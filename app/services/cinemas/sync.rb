module Cinemas
  # Mirrors one chain's UK cinema list (from its gem) into that chain's
  # cinemas. Cinemas are never deleted; missing ones become inactive.
  class Sync
    class EmptyList < StandardError; end

    Result = Data.define(:created, :updated, :deactivated)

    def self.call(chain_gem, source: chain_gem.namespace::Cinema, token: chain_gem.token)
      new(chain_gem, source:, token:).call
    end

    def initialize(chain_gem, source:, token:)
      @chain_gem = chain_gem
      @source = source
      @token = token
    end

    def call
      @token.call
      listed = @source.all
      raise EmptyList, "#{@chain_gem.name} returned no cinemas" if listed.empty?

      created = updated = 0

      Chain.transaction do
        chain = Chain.find_by(slug: @chain_gem.slug) || Chain.create!(
          slug: @chain_gem.slug, name: @chain_gem.name, base_url: @chain_gem.base_url, scraper_key: @chain_gem.scraper_key
        )
        seen = []

        listed.each do |listed_cinema|
          cinema = chain.cinemas.find_or_initialize_by(site_slug: listed_cinema.id.to_s)
          cinema.new_record? ? created += 1 : updated += 1
          cinema.update!(
            name: @chain_gem.cinema_name.call(listed_cinema),
            address: address(listed_cinema.adr),
            latitude: listed_cinema.latitude,
            longitude: listed_cinema.longitude,
            listings_url: listed_cinema.url,
            active: true
          )
          seen << cinema.id
        end

        deactivated = chain.cinemas.active.where.not(id: seen).update_all(active: false, updated_at: Time.current)
        Result.new(created:, updated:, deactivated:)
      end
    end

    private

    def address(adr)
      adr.values_at(:street_address, :extended_address, :locality).map { |part| part.to_s.strip.presence }.compact.join(", ")
    end
  end
end
