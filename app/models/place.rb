# A UK town, city, village or district to search around, from GeoNames.
class Place < ApplicationRecord
  APOSTROPHES = /['\u2019\u02BC`]/

  before_validation :set_searchable_names

  validates :geonames_id, presence: true, uniqueness: true
  validates :name, :nation, presence: true
  validates :latitude, numericality: { greater_than_or_equal_to: -90, less_than_or_equal_to: 90 }
  validates :longitude, numericality: { greater_than_or_equal_to: -180, less_than_or_equal_to: 180 }

  # The form names are compared in: no case, accents or punctuation.
  def self.normalize_name(text)
    text.to_s.downcase.unicode_normalize(:nfkd).gsub(/\p{Mn}/, "").gsub(APOSTROPHES, "").gsub(/[^\p{L}\p{N}]+/, " ").strip
  end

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
