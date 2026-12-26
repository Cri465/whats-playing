# A UK town, city, village or district to search around, from GeoNames.
class Place < ApplicationRecord
  APOSTROPHES = /['\u2019\u02BC`]/
  LONGEST_SEARCH = 100
  SHORTEST_SUGGESTION = 2
  # Enough for "birmingam"; lower starts matching names that only share a few letters.
  CLOSE_SPELLING = 0.4

  before_validation :set_searchable_names

  validates :geonames_id, presence: true, uniqueness: true
  validates :name, :nation, presence: true
  validates :latitude, numericality: { greater_than_or_equal_to: -90, less_than_or_equal_to: 90 }
  validates :longitude, numericality: { greater_than_or_equal_to: -180, less_than_or_equal_to: 180 }

  scope :largest_first, -> { order(population: :desc, name: :asc, id: :asc) }
  scope :named, ->(name) { where("places.names @> ARRAY[?]::varchar[]", name) }
  # Any word of the name, not just the first: "hul" is Kingston upon Hull.
  scope :with_word_starting, ->(text) {
    start = "#{sanitize_sql_like(text)}%"
    where("places.normalized_name LIKE ? OR places.normalized_name LIKE ?", start, "% #{start}")
  }
  scope :spelt_like, ->(name) {
    where("places.normalized_name % ?", name).where("similarity(places.normalized_name, ?) >= ?", name, CLOSE_SPELLING)
  }

  # Places with exactly that name, largest first.
  def self.exactly_named(text, limit: 10)
    name = searched_name(text)
    return [] if name.empty?

    largest_first.named(name).limit(limit).to_a
  end

  # Places with a word that starts that way, or failing that, ones spelt like it.
  # Largest first.
  def self.loosely_named(text, limit: 10)
    name = searched_name(text)
    return [] if name.empty?

    largest_first.with_word_starting(name).limit(limit).to_a.presence || largest_first.spelt_like(name).limit(limit).to_a
  end

  # Places to offer while a name is being typed: a word in the name starts that
  # way, or one of its names is exactly that. Largest first.
  def self.suggest(text, limit: 10)
    name = searched_name(text)
    return [] if name.length < SHORTEST_SUGGESTION

    with_word_starting(name).or(named(name)).largest_first.limit(limit).to_a
  end

  # The form names are compared in: no case, accents or punctuation.
  def self.normalize_name(text)
    text.to_s.downcase.unicode_normalize(:nfkd).gsub(/\p{Mn}/, "").gsub(APOSTROPHES, "").gsub(/[^\p{L}\p{N}]+/, " ").strip
  end

  # Typed text as a name to look for, cut short so a huge one costs nothing.
  def self.searched_name(text) = normalize_name(text.to_s.first(LONGEST_SEARCH))
  private_class_method :searched_name

  # The normalized names to find a place by, its own first.
  def self.searchable_names(name, other_names) = [ name, *other_names ].map { |text| normalize_name(text) }.compact_blank.uniq

  # "Leeds, Kent", or "Leeds, England" where the area only repeats the name.
  def label = "#{name}, #{area_repeats_name? ? nation : area}"

  private

  def area_repeats_name?
    area.blank? || " #{self.class.normalize_name(area)} ".include?(" #{normalized_name} ")
  end

  def set_searchable_names
    self.normalized_name = self.class.normalize_name(name)
    self.names = self.class.searchable_names(name, names)
  end
end
