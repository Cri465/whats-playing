module Odeon
  # Mirrors ODEON's UK cinema list (from the odeon_uk gem) into the ODEON
  # chain's cinemas. Cinemas are never deleted; missing ones become inactive.
  class CinemaSync
    class EmptyList < StandardError; end

    Result = Data.define(:created, :updated, :deactivated)

    CHAIN = { name: "ODEON", slug: "odeon", scraper_key: "odeon", base_url: "https://www.odeon.co.uk" }.freeze

    def self.call(source: OdeonUk::Cinema, token: -> { OdeonUk.ensure_token! })
      new(source:, token:).call
    end

    def initialize(source:, token:)
      @source = source
      @token = token
    end

    def call
      @token.call
      listed = @source.all
      raise EmptyList, "ODEON returned no cinemas" if listed.empty?

      created = updated = 0

      Chain.transaction do
        chain = Chain.find_by(slug: CHAIN[:slug]) || Chain.create!(CHAIN)
        seen = []

        listed.each do |odeon|
          cinema = chain.cinemas.find_or_initialize_by(site_slug: odeon.id)
          cinema.new_record? ? created += 1 : updated += 1
          cinema.update!(
            name: "ODEON #{odeon.name}",
            address: address(odeon.adr),
            latitude: odeon.latitude,
            longitude: odeon.longitude,
            listings_url: odeon.url,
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
