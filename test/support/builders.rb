module Builders
  def create_chain(**attrs)
    n = next_builder_number
    Chain.create!({
      name: "Chain #{n}", slug: "chain-#{n}", scraper_key: "fixture", base_url: "https://chain-#{n}.example.com"
    }.merge(attrs))
  end

  def create_cinema(**attrs)
    n = next_builder_number
    Cinema.create!({
      chain: create_chain, name: "Cinema #{n}"
    }.merge(attrs))
  end

  def create_film(title: "Vertigo", year: 1958, **attrs)
    Film.create!({ title: title, year: year }.merge(attrs))
  end

  def create_release(**attrs)
    Release.create!({ kind: "wide", starts_on: Date.new(2026, 6, 1) }.merge(attrs)) { |release| release.film ||= create_film }
  end

  def create_scrape_run(**attrs)
    ScrapeRun.create!({ status: "running" }.merge(attrs)) { |run| run.chain ||= create_chain }
  end

  def create_user(**attrs)
    User.create!({ email: "user-#{next_builder_number}@example.com", password: "password123" }.merge(attrs))
  end

  def create_place(name: "Leeds", **attrs)
    Place.create!({
      geonames_id: Place.maximum(:geonames_id).to_i + 1, name: name,
      nation: "England", latitude: 53.79648, longitude: -1.54785
    }.merge(attrs))
  end

  def create_showing(**attrs)
    Showing.create!({ starts_at: 2.days.from_now.change(usec: 0) }.merge(attrs)) do |showing|
      showing.release ||= create_release(film: create_film(title: "Film #{next_builder_number}"))
      showing.cinema ||= create_cinema
    end
  end

  private

  def next_builder_number
    @builder_number = (@builder_number || 0) + 1
    "#{Process.pid}-#{@builder_number}"
  end
end
