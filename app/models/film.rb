class Film < ApplicationRecord
  FIRST_YEAR = 1888
  POSTER_WIDTHS = [ 185, 342, 500 ]
  # A bare file name, so TMDB's text can't point the image anywhere else.
  POSTER_PATH = %r{\A/[\w.-]+\z}

  # How cinemas' titles for filmed stage shows start.
  STAGE_BROADCAST = /\A\s*(?:RBO|(?:The )?Royal (?:Ballet|Opera)|Met Opera|National Theatre|NT Live|RSC Live|Bolshoi|Paris Opera)\b/i

  normalizes :tmdb_id, with: ->(value) { value.strip.presence }

  has_many :film_aliases, dependent: :nullify
  has_many :identifiers, class_name: "FilmIdentifier", dependent: :delete_all, inverse_of: :film
  has_many :candidates, class_name: "FilmCandidate", dependent: :delete_all, inverse_of: :film
  has_many :releases, dependent: :destroy
  has_many :user_films, dependent: :destroy

  scope :verified, -> { where.not(tmdb_id: nil) }
  scope :unverified, -> { where(tmdb_id: nil) }
  scope :awaiting_review, -> { unverified.where(id: FilmCandidate.pending.select(:film_id)) }

  after_create_commit :verify, unless: :verified?

  # Also before_save, so a save that skips validation still has its key.
  before_validation :set_normalized_title
  before_save :set_normalized_title

  validates :title, presence: true
  # Verified films are told apart by their tmdb_id, so only unverified films must have unique titles.
  validates :normalized_title, uniqueness: { scope: :year, conditions: -> { where(tmdb_id: nil) } }, if: -> { tmdb_id.nil? && year.present? }
  validates :normalized_title, uniqueness: { conditions: -> { where(year: nil, tmdb_id: nil) } }, if: -> { tmdb_id.nil? && year.nil? }
  validates :year, numericality: { only_integer: true, greater_than_or_equal_to: FIRST_YEAR }, allow_nil: true
  validate :year_not_too_far_ahead
  validates :tmdb_id, uniqueness: true, allow_nil: true

  def verified? = tmdb_id.present?

  # A filmed stage show, going by any cinema's title for it.
  def stage_broadcast? = film_aliases.any? { |film_alias| film_alias.raw_title.match?(STAGE_BROADCAST) }

  def poster_url(width)
    "https://image.tmdb.org/t/p/w#{width}#{poster_path}" if poster_path&.match?(POSTER_PATH)
  end

  def verify = Films::VerifyJob.perform_later(self)

  def confirm(movie) = Films::Verify.call(self, movie)

  def dismiss_candidates = candidates.pending.update_all(status: "rejected")

  def first_showing = releases.flat_map(&:showings).min_by(&:starts_at)

  # The next showing at each cinema that has one, soonest first. Any screen
  # counts unless premium is true. cinemas narrows it, for example to
  # user.followed_cinemas.
  def next_showings(cinemas: Cinema.all, premium: false)
    listed = Cinema.active.joins(:chain).merge(Chain.active)
    showings = Showing.of_film(self).where(cinema: listed).where(cinema: cinemas)
    showings = showings.premium if premium
    showings.next_per_cinema.preload(:cinema)
  end

  def next_premium_showings(cinemas: Cinema.all) = next_showings(cinemas:, premium: true)

  private

  def set_normalized_title
    self.normalized_title = Films::TitleNormalizer.call(title).title
  end

  def year_not_too_far_ahead
    last_year = Date.current.year + 2
    errors.add(:year, "must be #{last_year} or earlier") if year && year > last_year
  end
end
