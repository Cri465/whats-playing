class Film < ApplicationRecord
  has_many :releases, dependent: :destroy
  has_many :film_aliases, dependent: :nullify
  has_many :user_films, dependent: :destroy
  has_many :watchers, through: :user_films, source: :user

  before_validation :set_normalized_title

  validates :title, presence: true
  validates :normalized_title, presence: true,
            uniqueness: { scope: :year, case_sensitive: false }
  validates :year, numericality: {
    only_integer: true, greater_than_or_equal_to: 1888,
    less_than_or_equal_to: ->(_film) { Date.current.year + 2 }
  }, allow_nil: true
  validates :tmdb_id, uniqueness: true, allow_nil: true

  private

  def set_normalized_title
    self.normalized_title = Films::TitleNormalizer.call(title).title
  end
end
