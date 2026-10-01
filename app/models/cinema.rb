class Cinema < ApplicationRecord
  belongs_to :chain
  has_many :showings, dependent: :destroy
  has_many :user_cinemas, dependent: :destroy
  has_many :followers, through: :user_cinemas, source: :user

  validates :name, presence: true
  validates :site_slug, uniqueness: { scope: :chain_id }, allow_nil: true
  validates :latitude, numericality: { greater_than_or_equal_to: -90, less_than_or_equal_to: 90 },
            allow_nil: true
  validates :longitude, numericality: { greater_than_or_equal_to: -180, less_than_or_equal_to: 180 },
            allow_nil: true

  scope :active, -> { where(active: true) }
  scope :geocoded, -> { where.not(latitude: nil).where.not(longitude: nil) }

  def coordinates
    return nil if latitude.nil? || longitude.nil?

    [ latitude.to_f, longitude.to_f ]
  end
end
