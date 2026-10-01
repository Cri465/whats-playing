class Release < ApplicationRecord
  KINDS = %w[wide limited re_release preview special].freeze

  # Nothing in phase 1 infers "limited"; it is reserved for seeded and
  # manually curated data.
  SPECIAL_INTEREST_KINDS = (KINDS - %w[wide]).freeze

  belongs_to :film
  has_many :showings, dependent: :destroy

  before_validation { self.ends_on ||= starts_on }

  validates :kind, inclusion: { in: KINDS }
  validates :starts_on, presence: true
  validate :ends_on_not_before_starts_on

  scope :of_kind, ->(kind) { where(kind: kind) }
  scope :special_interest, -> { where(kind: SPECIAL_INTEREST_KINDS) }

  # starts_on/ends_on are observed bounds. ends_on is the last showing we know
  # about, bounded by how far ahead chains publish — never a closing date.
  def covers?(date)
    return false if starts_on.nil? || ends_on.nil?

    (starts_on..ends_on).cover?(date)
  end

  private

  def ends_on_not_before_starts_on
    return if starts_on.nil? || ends_on.nil?
    return if ends_on >= starts_on

    errors.add(:ends_on, "must not be before the start date")
  end
end
