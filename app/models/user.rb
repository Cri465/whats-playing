class User < ApplicationRecord
  devise :database_authenticatable, :registerable,
         :recoverable, :rememberable, :validatable
  has_many :user_cinemas, dependent: :destroy
  has_many :cinemas, through: :user_cinemas
  has_many :user_films, dependent: :destroy
  has_many :films, through: :user_films

  validates :search_radius_miles, numericality: { only_integer: true, greater_than_or_equal_to: 1, less_than_or_equal_to: 500 }
  validates :home_latitude, numericality: { greater_than_or_equal_to: -90, less_than_or_equal_to: 90 }, allow_nil: true
  validates :home_longitude, numericality: { greater_than_or_equal_to: -180, less_than_or_equal_to: 180 }, allow_nil: true

  def located?
    home_latitude.present? && home_longitude.present?
  end
end
