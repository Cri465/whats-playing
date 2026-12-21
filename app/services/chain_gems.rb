# The chains read through gems, in display order.
module ChainGems
  ALL = [
    ChainGem.new(slug: "odeon", name: "ODEON", base_url: "https://www.odeon.co.uk", namespace: OdeonUk,
                 film_scheme: "odeon", token: -> { OdeonUk.ensure_token! }, cinema_name: ->(cinema) { "ODEON #{cinema.name}" }),
    ChainGem.new(slug: "vue", name: "Vue", base_url: "https://www.myvue.com", namespace: VueUk,
                 film_scheme: "vue", token: -> { }, cinema_name: ->(cinema) { cinema.full_name }),
    ChainGem.new(slug: "cineworld", name: "Cineworld", base_url: "https://www.cineworld.co.uk", namespace: CineworldUk,
                 film_scheme: "cineworld", token: -> { CineworldUk.ensure_token! }, cinema_name: ->(cinema) { cinema.full_name }),
    ChainGem.new(slug: "everyman", name: "Everyman", base_url: "https://www.everymancinema.com", namespace: EverymanUk,
                 film_scheme: "boxoffice", token: -> { }, cinema_name: ->(cinema) { cinema.full_name }),
    ChainGem.new(slug: "showcase", name: "Showcase", base_url: "https://www.showcasecinemas.co.uk", namespace: ShowcaseUk,
                 film_scheme: "boxoffice", token: -> { }, cinema_name: ->(cinema) { cinema.full_name })
  ].freeze

  def self.all = ALL

  def self.fetch(slug) = ALL.find { |chain| chain.slug == slug } || raise(KeyError, "unknown chain #{slug.inspect}")
end
