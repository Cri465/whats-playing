# One spell of a film in cinemas. `ends_on` is the last showing known so far.
class Release < ApplicationRecord
  KINDS = %w[wide limited re_release preview special].freeze

  belongs_to :film, inverse_of: :releases
  has_many :showings, dependent: :destroy

  before_validation { self.ends_on ||= starts_on }

  validates :kind, presence: true
  validates :kind, inclusion: { in: KINDS }, allow_blank: true
  validates :starts_on, presence: true
  validate :ends_on_not_before_starts_on

  def covers?(date) = date.between?(starts_on, ends_on)

  private

  def ends_on_not_before_starts_on
    errors.add(:ends_on, "can't be before starts_on") if starts_on && ends_on && ends_on < starts_on
  end
end
