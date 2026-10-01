# What's Playing Phase 1 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build a Rails 8 skeleton for What's Playing with the full schema, film-matching and release-derivation logic, a fixture-backed scraper seam, radius search, and a plain listings page — no network scraping and no geocoding.

**Architecture:** Three separated concerns — fetch (scrapers return plain value objects and never touch the database), interpret (title normalization, film matching, release derivation as pure-ish units), store (a single importer owning all writes plus scrape provenance). Geography is Haversine SQL isolated behind one query object. Adding a real chain in phase 2 should be one new file under `app/scrapers/`.

**Tech Stack:** Ruby 4.0.4, Rails 8.1.3, PostgreSQL with `pg_trgm`, Devise, minitest, Propshaft, import maps, Solid Queue.

**Spec:** `docs/superpowers/specs/2026-10-01-whats-playing-design.md`

## Global Constraints

- Ruby 4.0.4, Rails 8.1.3, PostgreSQL. App name `whats-playing`, Rails module `WhatsPlaying`.
- Postgres role `chrisminns` does not yet exist on this machine; Task 1 creates it and requires one `sudo` command the human partner may need to run.
- `Showing` stores formats in a column named `formats`, never `attributes` — `attributes` is a core ActiveRecord method and a column of that name would shadow it.
- No network access from any code in this phase. Scrapers read local files only. Any test that would make an HTTP request is a plan violation.
- No Google Places, no TMDB, no scheduled jobs, no styling. Hooks for them must exist; implementations must not.
- `Release.kind` is one of `wide`, `limited`, `re_release`, `preview`, `special`. Nothing in phase 1 infers `limited` — it is reserved for seeds and manual data, and that is intentional, not an omission.
- `starts_on` / `ends_on` on `Release` are observed bounds. No code may treat `ends_on` as a closing date, and no view may render it as "ends <date>".
- Columns that participate in a unique index are `NOT NULL` with a default, because Postgres treats `NULL`s as distinct and would let duplicates through.
- Delete every fixture `.yml` file Rails generators create. Tests build their records explicitly through the helpers in `test/support/factories.rb`.
- Every task ends with a commit. Commit messages use Conventional Commits (`feat:`, `test:`, `chore:`).

## Review Focus

Five input classes the spec implies but does not pin down, each most likely to bite a real user, with the test that covers it folded into the owning task:

1. **Titles that are themselves years** — `1917`, `2001: A Space Odyssey`. Parsing a bare four-digit number as the release year would mangle both. Year extraction must only trust a parenthesised year. Covered in Task 5.
2. **Showings with no screen name** — many chains omit it. With `screen_name` nullable, the unique index would not deduplicate and every re-scrape would insert fresh rows. Covered in Task 10 (`NOT NULL DEFAULT ''`) and Task 11 (re-import creates no duplicates).
3. **A signed-in user with no home coordinates** — the state every account is in immediately after signup, since phase 1 has no geocoding. The listings page must prompt for a location, not raise. Covered in Task 14.
4. **Garbage `radius` and `days` params** — `?radius=abc`, `?days=99999`, negative values. These arrive from link-sharing and crawlers. Must clamp to sane bounds, never error, never attempt an unbounded query. Covered in Task 14.
5. **A scraped `site_slug` matching no Cinema** — guaranteed the first time a chain adds a venue. Must be skipped and counted, never abort the whole import. Covered in Task 11.

---

## File Structure

```
app/models/
  user.rb              devise; home coordinates, search radius
  chain.rb             scraper_key, base_url, refresh interval
  cinema.rb            site_slug, coordinates, due_for_refresh scope
  film.rb              the work; normalized_title maintained on save
  film_alias.rb        raw chain title -> film (film nullable = unmatched)
  release.rb           theatrical engagement; (film, kind) + observed window
  showing.rb           one screening at one cinema at one time
  scrape_run.rb        one execution of one scraper; provenance only
  user_film.rb         watchlist join
  user_cinema.rb       followed-cinema join; makes a cinema scrapable
app/queries/
  showings_near_query.rb      the only consumer of Haversine SQL
app/scrapers/
  showing_data.rb      Data.define value object; no ActiveRecord
  base.rb              abstract; #fetch_showings(cinemas) -> [ShowingData]
  fixture.rb           reads db/scrape_fixtures/<chain-slug>.json
  registry.rb          scraper_key -> class
app/services/
  films/title_normalizer.rb   pure; cleaned title + year + stripped tokens
  films/kind_inference.rb     pure; tokens + film year -> Release kind
  films/matcher.rb            raw title -> Film or nil, via FilmAlias
  releases/resolver.rb        (film, kind, date) -> Release, 21-day gap rule
  showings/importer.rb        the only writer of Showing rows
app/controllers/
  showings_controller.rb      one index action
app/views/showings/
  index.html.erb              deliberately unstyled
lib/geo/haversine.rb          Ruby distance + SQL fragment
db/scrape_fixtures/           committed fake listings for both chains
test/support/factories.rb     explicit record builders used by all tests
```

Rationale for two file-structure choices that deviate from the spec's
wording, both deliberate:

- Fixture listings live in `db/scrape_fixtures/`, not
  `test/fixtures/files/`, because the seed-and-import acceptance path must
  run in development. `Scrapers::Fixture.fixture_root` is overridable so
  tests can point elsewhere.
- `kind` inference is its own file rather than living inside the
  normalizer, because it needs the `Film` record (for `year`) while the
  normalizer must stay a pure string function.

---

## Task 1: Rails application skeleton

**Files:**
- Create: the whole Rails app at the repository root
- Create: `test/support/factories.rb`
- Modify: `test/test_helper.rb`
- Modify: `Gemfile`

**Interfaces:**
- Consumes: nothing
- Produces: a booting Rails app, `bin/rails test` green, `pg_trgm` enabled, `test/support/factories.rb` loaded by `test_helper`

- [ ] **Step 1: Create the Postgres role**

This machine has Postgres running but no role for the current user. Run:

```bash
sudo -u postgres createuser -s chrisminns
```

If `sudo` is unavailable in this session, stop and ask the human partner to run it as `! sudo -u postgres createuser -s chrisminns`. Verify:

```bash
psql -l
```

Expected: a table of databases, no `FATAL: role "chrisminns" does not exist`.

- [ ] **Step 2: Generate the Rails app in place**

The repository root already exists and contains `docs/` and a git repo. Generate into it:

```bash
rails new . --database=postgresql --skip-kamal --skip-docker --name=whats-playing
```

Answer `n` if asked to overwrite anything under `docs/`.

- [ ] **Step 3: Create the databases**

```bash
bin/rails db:create
```

Expected: `Created database 'whats_playing_development'` and `..._test`.

- [ ] **Step 4: Run the generated test suite**

```bash
bin/rails test
```

Expected: PASS with 0 failures (likely 0 tests).

- [ ] **Step 5: Enable pg_trgm**

```bash
bin/rails generate migration EnablePgTrgm
```

Write the migration body:

```ruby
class EnablePgTrgm < ActiveRecord::Migration[8.1]
  def change
    enable_extension "pg_trgm"
  end
end
```

- [ ] **Step 6: Migrate and confirm the extension**

```bash
bin/rails db:migrate
psql whats_playing_development -c "select extname from pg_extension where extname = 'pg_trgm';"
```

Expected: one row, `pg_trgm`.

- [ ] **Step 7: Add the factories file**

Create `test/support/factories.rb`. Later tasks add methods here; it starts with the helpers Task 2 onward need:

```ruby
module Factories
  def create_chain(name: "Picturehouse", slug: "picturehouse", scraper_key: "fixture",
                   base_url: "https://example.test", **extra)
    Chain.create!(name:, slug:, scraper_key:, base_url:, **extra)
  end

  def create_cinema(chain: nil, name: "The Ritzy", site_slug: "the-ritzy",
                    latitude: 51.4613, longitude: -0.1156, **extra)
    Cinema.create!(chain: chain || create_chain, name:, site_slug:,
                   latitude:, longitude:, **extra)
  end
end
```

- [ ] **Step 8: Load factories in the test helper**

In `test/test_helper.rb`, remove the `fixtures :all` line and require the factories:

```ruby
ENV["RAILS_ENV"] ||= "test"
require_relative "../config/environment"
require "rails/test_help"
require_relative "support/factories"

module ActiveSupport
  class TestCase
    parallelize(workers: :number_of_processors)
    include Factories
  end
end
```

- [ ] **Step 9: Delete generated fixture files**

```bash
rm -f test/fixtures/*.yml
```

- [ ] **Step 10: Run the suite again**

```bash
bin/rails test
```

Expected: PASS. (The factories reference models that do not exist yet, but nothing calls them, so nothing loads them.)

- [ ] **Step 11: Commit**

```bash
git add -A
git commit -m "chore: generate Rails skeleton with postgres and pg_trgm"
```

---

## Task 2: Geo::Haversine

**Files:**
- Create: `lib/geo/haversine.rb`
- Create: `test/lib/geo/haversine_test.rb`
- Modify: `config/application.rb`

**Interfaces:**
- Consumes: nothing
- Produces:
  - `Geo::Haversine.distance_miles(lat1, lon1, lat2, lon2) -> Float`
  - `Geo::Haversine.distance_sql(latitude:, longitude:, table: "cinemas") -> String` — a SQL scalar expression yielding miles, with the point's coordinates interpolated as literal floats

- [ ] **Step 1: Write the failing test**

Create `test/lib/geo/haversine_test.rb`. The two reference distances are real: Brixton Ritzy to Curzon Soho is about 3.6 miles; Ritzy to Hackney Picturehouse about 6.1 miles.

```ruby
require "test_helper"

class Geo::HaversineTest < ActiveSupport::TestCase
  RITZY = [51.4613, -0.1156].freeze
  CURZON_SOHO = [51.5129, -0.1316].freeze
  HACKNEY = [51.5470, -0.0552].freeze

  test "distance between a point and itself is zero" do
    assert_in_delta 0.0, Geo::Haversine.distance_miles(*RITZY, *RITZY), 0.0001
  end

  test "distance between two known London venues in miles" do
    assert_in_delta 3.65, Geo::Haversine.distance_miles(*RITZY, *CURZON_SOHO), 0.15
    assert_in_delta 6.10, Geo::Haversine.distance_miles(*RITZY, *HACKNEY), 0.2
  end

  test "distance is symmetric" do
    there = Geo::Haversine.distance_miles(*RITZY, *HACKNEY)
    back = Geo::Haversine.distance_miles(*HACKNEY, *RITZY)
    assert_in_delta there, back, 0.0001
  end

  test "distance_sql interpolates coordinates as literals and names the table" do
    sql = Geo::Haversine.distance_sql(latitude: 51.5, longitude: -0.12, table: "cinemas")

    assert_includes sql, "cinemas.latitude"
    assert_includes sql, "cinemas.longitude"
    assert_includes sql, "51.5"
    assert_includes sql, "-0.12"
  end

  test "distance_sql rejects non-numeric coordinates" do
    assert_raises(ArgumentError) do
      Geo::Haversine.distance_sql(latitude: "51.5); drop table cinemas; --", longitude: 0)
    end
  end
end
```

The test that runs `distance_sql` against real rows needs the `Cinema`
model, so it lives in Task 3 rather than here.

- [ ] **Step 2: Run the test to verify it fails**

```bash
bin/rails test test/lib/geo/haversine_test.rb
```

Expected: FAIL with `uninitialized constant Geo`.

- [ ] **Step 3: Write the implementation**

Create `lib/geo/haversine.rb`:

```ruby
module Geo
  # Great-circle distance in statute miles. Deliberately not PostGIS: UK
  # cinemas number in the hundreds, so a scalar expression over an
  # unindexed table is fast enough and keeps deployment portable.
  module Haversine
    EARTH_RADIUS_MILES = 3959.0

    class << self
      def distance_miles(lat1, lon1, lat2, lon2)
        rlat1, rlon1, rlat2, rlon2 = [ lat1, lon1, lat2, lon2 ].map { |d| to_radians(Float(d)) }

        dlat = rlat2 - rlat1
        dlon = rlon2 - rlon1

        a = (Math.sin(dlat / 2)**2) +
            (Math.cos(rlat1) * Math.cos(rlat2) * (Math.sin(dlon / 2)**2))

        EARTH_RADIUS_MILES * 2 * Math.asin(Math.sqrt(a))
      end

      # Returns a SQL scalar expression in miles between the given point and
      # each row of +table+. Coordinates are cast through Float() so the
      # result is never a vector for injection.
      def distance_sql(latitude:, longitude:, table: "cinemas")
        lat = Float(latitude)
        lon = Float(longitude)
        rad = Math::PI / 180

        <<~SQL.squish
          (#{EARTH_RADIUS_MILES} * 2 * ASIN(SQRT(
            POWER(SIN(((#{table}.latitude - #{lat}) * #{rad}) / 2), 2) +
            COS(#{table}.latitude * #{rad}) * COS(#{lat} * #{rad}) *
            POWER(SIN(((#{table}.longitude - #{lon}) * #{rad}) / 2), 2)
          )))
        SQL
      end

      private

      def to_radians(degrees)
        degrees * Math::PI / 180
      end
    end
  end
end
```

`Float("51.5); drop table…")` raises `ArgumentError`, which is what the injection test asserts.

- [ ] **Step 4: Put lib on the autoload path**

In `config/application.rb`, inside the `Application` class:

```ruby
config.autoload_lib(ignore: %w[assets tasks])
```

Rails 8 generates this line already — confirm it is present and uncommented rather than adding a duplicate.

- [ ] **Step 5: Run the test to verify it passes**

```bash
bin/rails test test/lib/geo/haversine_test.rb
```

Expected: PASS, 5 runs.

- [ ] **Step 6: Commit**

```bash
git add lib/geo test/lib config/application.rb
git commit -m "feat: add Haversine distance helper with SQL fragment"
```

---

## Task 3: Chain and Cinema

**Files:**
- Create: `db/migrate/*_create_chains.rb`, `db/migrate/*_create_cinemas.rb`
- Create: `app/models/chain.rb`, `app/models/cinema.rb`
- Create: `test/models/chain_test.rb`, `test/models/cinema_test.rb`
- Modify: `test/lib/geo/haversine_test.rb`

**Interfaces:**
- Consumes: `Geo::Haversine.distance_sql` (Task 2)
- Produces:
  - `Chain` with `name`, `slug`, `scraper_key`, `base_url`, `active`, `refresh_interval_hours`, `robots_checked_at`; `has_many :cinemas`; scope `active`
  - `Cinema` with `chain`, `name`, `site_slug`, `address`, `postcode`, `latitude`, `longitude`, `active`, `last_scraped_at`; scopes `active`, `geocoded`
  - `Cinema#coordinates -> [Float, Float] | nil`

- [ ] **Step 1: Write the failing model tests**

Create `test/models/chain_test.rb`:

```ruby
require "test_helper"

class ChainTest < ActiveSupport::TestCase
  test "requires a name, slug, scraper_key and base_url" do
    chain = Chain.new

    assert_not chain.valid?
    assert_includes chain.errors.attribute_names, :name
    assert_includes chain.errors.attribute_names, :slug
    assert_includes chain.errors.attribute_names, :scraper_key
    assert_includes chain.errors.attribute_names, :base_url
  end

  test "slug is unique" do
    create_chain(slug: "curzon")
    duplicate = Chain.new(name: "Other", slug: "curzon", scraper_key: "fixture",
                          base_url: "https://example.test")

    assert_not duplicate.valid?
    assert_includes duplicate.errors.attribute_names, :slug
  end

  test "defaults to active with a 24 hour refresh interval" do
    chain = create_chain

    assert chain.active?
    assert_equal 24, chain.refresh_interval_hours
  end

  test "refresh_interval_hours must be positive" do
    chain = Chain.new(refresh_interval_hours: 0)

    assert_not chain.valid?
    assert_includes chain.errors.attribute_names, :refresh_interval_hours
  end

  test "active scope excludes inactive chains" do
    live = create_chain(slug: "live")
    create_chain(slug: "dead", active: false)

    assert_equal [ live ], Chain.active.to_a
  end
end
```

Create `test/models/cinema_test.rb`:

```ruby
require "test_helper"

class CinemaTest < ActiveSupport::TestCase
  test "requires a chain and a name" do
    cinema = Cinema.new

    assert_not cinema.valid?
    assert_includes cinema.errors.attribute_names, :chain
    assert_includes cinema.errors.attribute_names, :name
  end

  test "site_slug is unique per chain but reusable across chains" do
    picturehouse = create_chain(slug: "picturehouse")
    curzon = create_chain(slug: "curzon")
    create_cinema(chain: picturehouse, site_slug: "soho")

    cross_chain = Cinema.new(chain: curzon, name: "Curzon Soho", site_slug: "soho")
    assert cross_chain.valid?

    same_chain = Cinema.new(chain: picturehouse, name: "Other", site_slug: "soho")
    assert_not same_chain.valid?
    assert_includes same_chain.errors.attribute_names, :site_slug
  end

  test "site_slug may be blank for a venue with no scraper mapping" do
    cinema = Cinema.new(chain: create_chain, name: "Discovered Venue", site_slug: nil)

    assert cinema.valid?
  end

  test "two venues with no site_slug can coexist in one chain" do
    chain = create_chain
    create_cinema(chain: chain, name: "One", site_slug: nil)
    second = Cinema.new(chain: chain, name: "Two", site_slug: nil)

    assert second.valid?
    assert second.save
  end

  test "latitude and longitude must be within valid ranges" do
    cinema = Cinema.new(chain: create_chain, name: "Nowhere",
                        latitude: 91.0, longitude: 181.0)

    assert_not cinema.valid?
    assert_includes cinema.errors.attribute_names, :latitude
    assert_includes cinema.errors.attribute_names, :longitude
  end

  test "geocoded scope excludes venues missing coordinates" do
    placed = create_cinema(site_slug: "placed")
    create_cinema(site_slug: "unplaced", latitude: nil, longitude: nil)

    assert_equal [ placed ], Cinema.geocoded.to_a
  end

  test "coordinates returns a pair, or nil when ungeocoded" do
    assert_equal [ 51.4613, -0.1156 ], create_cinema.coordinates
    assert_nil create_cinema(site_slug: "x", latitude: nil, longitude: nil).coordinates
  end
end
```

- [ ] **Step 2: Run the tests to verify they fail**

```bash
bin/rails test test/models
```

Expected: FAIL with `uninitialized constant ChainTest::Chain`.

- [ ] **Step 3: Generate the migrations**

```bash
bin/rails generate migration CreateChains
bin/rails generate migration CreateCinemas
```

Write the chains migration body:

```ruby
class CreateChains < ActiveRecord::Migration[8.1]
  def change
    create_table :chains do |t|
      t.string :name, null: false
      t.string :slug, null: false
      t.string :scraper_key, null: false
      t.string :base_url, null: false
      t.boolean :active, null: false, default: true
      t.integer :refresh_interval_hours, null: false, default: 24
      t.datetime :robots_checked_at

      t.timestamps
    end

    add_index :chains, :slug, unique: true
  end
end
```

Write the cinemas migration body:

```ruby
class CreateCinemas < ActiveRecord::Migration[8.1]
  def change
    create_table :cinemas do |t|
      t.references :chain, null: false, foreign_key: true
      t.string :name, null: false
      t.string :site_slug
      t.string :address
      t.string :postcode
      t.decimal :latitude, precision: 9, scale: 6
      t.decimal :longitude, precision: 9, scale: 6
      t.boolean :active, null: false, default: true
      t.datetime :last_scraped_at

      t.timestamps
    end

    # Partial index: a venue discovered without a scraper mapping has a NULL
    # site_slug, and many such venues may coexist in one chain.
    add_index :cinemas, [ :chain_id, :site_slug ], unique: true,
              where: "site_slug IS NOT NULL"
    add_index :cinemas, [ :latitude, :longitude ]
  end
end
```

- [ ] **Step 4: Write the models**

Create `app/models/chain.rb`:

```ruby
class Chain < ApplicationRecord
  has_many :cinemas, dependent: :destroy
  has_many :scrape_runs, dependent: :destroy

  validates :name, :slug, :scraper_key, :base_url, presence: true
  validates :slug, uniqueness: true
  validates :refresh_interval_hours, numericality: { greater_than: 0, only_integer: true }

  scope :active, -> { where(active: true) }
end
```

`has_many :scrape_runs` refers to a model created in Task 10. Rails
resolves associations lazily, so this does not break until something calls
it — and nothing does until Task 10.

Create `app/models/cinema.rb`:

```ruby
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
```

`has_many :showings` and `:user_cinemas` also point at models from later
tasks, for the same reason.

- [ ] **Step 5: Migrate**

```bash
bin/rails db:migrate
```

- [ ] **Step 6: Run the tests to verify they pass**

```bash
bin/rails test test/models
```

Expected: PASS, 13 runs.

- [ ] **Step 7: Add the SQL-versus-Ruby agreement test**

Append to `test/lib/geo/haversine_test.rb`, inside the class:

```ruby
  test "distance_sql agrees with the Ruby implementation against real rows" do
    cinema = create_cinema(latitude: HACKNEY[0], longitude: HACKNEY[1])
    sql = Geo::Haversine.distance_sql(latitude: RITZY[0], longitude: RITZY[1])

    from_db = Cinema.where(id: cinema.id).pick(Arel.sql("#{sql} AS distance")).to_f

    assert_in_delta Geo::Haversine.distance_miles(*RITZY, *HACKNEY), from_db, 0.01
  end
```

- [ ] **Step 8: Run it**

```bash
bin/rails test test/lib/geo/haversine_test.rb
```

Expected: PASS, 6 runs. If the delta fails, the SQL and Ruby formulas have
diverged — fix the SQL, not the tolerance.

- [ ] **Step 9: Commit**

```bash
git add -A
git commit -m "feat: add Chain and Cinema models"
```

---

## Task 4: Devise and User

**Files:**
- Modify: `Gemfile`
- Create: `db/migrate/*_devise_create_users.rb`, `db/migrate/*_add_location_to_users.rb`
- Create: `app/models/user.rb`
- Create: `test/models/user_test.rb`
- Modify: `test/support/factories.rb`, `test/test_helper.rb`, `config/environments/test.rb`

**Interfaces:**
- Consumes: nothing
- Produces:
  - `User` with Devise `database_authenticatable`, `registerable`, `rememberable`, `validatable`; plus `home_postcode`, `home_latitude`, `home_longitude`, `search_radius_miles`
  - `User#home_coordinates -> [Float, Float] | nil`
  - `User#located? -> Boolean`
  - `create_user(...)` factory
  - Devise integration test helpers available in `ActionDispatch::IntegrationTest`

- [ ] **Step 1: Install Devise**

```bash
bundle add devise
bin/rails generate devise:install
```

- [ ] **Step 2: Set the test-environment mailer host**

Devise's installer prints a reminder. In `config/environments/test.rb`, inside the configure block:

```ruby
  config.action_mailer.default_url_options = { host: "localhost", port: 3000 }
```

Add the same line to `config/environments/development.rb`.

- [ ] **Step 3: Write the failing test**

Create `test/models/user_test.rb`:

```ruby
require "test_helper"

class UserTest < ActiveSupport::TestCase
  test "requires an email and password" do
    user = User.new

    assert_not user.valid?
    assert_includes user.errors.attribute_names, :email
    assert_includes user.errors.attribute_names, :password
  end

  test "email is unique" do
    create_user(email: "a@example.test")
    duplicate = User.new(email: "a@example.test", password: "password123")

    assert_not duplicate.valid?
    assert_includes duplicate.errors.attribute_names, :email
  end

  test "defaults to a ten mile search radius" do
    assert_equal 10, create_user.search_radius_miles
  end

  test "search_radius_miles must be positive and bounded" do
    assert_not User.new(search_radius_miles: 0).valid?
    assert_not User.new(search_radius_miles: 501).valid?
  end

  test "a new user has no home coordinates" do
    user = create_user

    assert_nil user.home_coordinates
    assert_not user.located?
  end

  test "located? is true once coordinates are set" do
    user = create_user(home_latitude: 51.5, home_longitude: -0.12)

    assert_equal [ 51.5, -0.12 ], user.home_coordinates
    assert user.located?
  end

  test "coordinates must be within valid ranges" do
    user = User.new(home_latitude: 91.0, home_longitude: -181.0)

    assert_not user.valid?
    assert_includes user.errors.attribute_names, :home_latitude
    assert_includes user.errors.attribute_names, :home_longitude
  end
end
```

- [ ] **Step 4: Run the test to verify it fails**

```bash
bin/rails test test/models/user_test.rb
```

Expected: FAIL with `uninitialized constant UserTest::User`.

- [ ] **Step 5: Generate the Devise model and location migration**

```bash
bin/rails generate devise User
bin/rails generate migration AddLocationToUsers
```

In the generated Devise migration, leave the defaults but comment out
nothing — `database_authenticatable`, `recoverable`, `rememberable` and
`validatable` columns are all fine to keep.

Write the location migration body:

```ruby
class AddLocationToUsers < ActiveRecord::Migration[8.1]
  def change
    add_column :users, :home_postcode, :string
    add_column :users, :home_latitude, :decimal, precision: 9, scale: 6
    add_column :users, :home_longitude, :decimal, precision: 9, scale: 6
    add_column :users, :search_radius_miles, :integer, null: false, default: 10
  end
end
```

- [ ] **Step 6: Write the model**

Replace `app/models/user.rb`:

```ruby
class User < ApplicationRecord
  devise :database_authenticatable, :registerable, :recoverable,
         :rememberable, :validatable

  has_many :user_cinemas, dependent: :destroy
  has_many :cinemas, through: :user_cinemas
  has_many :user_films, dependent: :destroy
  has_many :films, through: :user_films

  validates :search_radius_miles,
            numericality: { only_integer: true, greater_than: 0, less_than_or_equal_to: 500 }
  validates :home_latitude,
            numericality: { greater_than_or_equal_to: -90, less_than_or_equal_to: 90 },
            allow_nil: true
  validates :home_longitude,
            numericality: { greater_than_or_equal_to: -180, less_than_or_equal_to: 180 },
            allow_nil: true

  # Phase 1 has no geocoding, so every account starts unlocated. Callers must
  # handle that rather than assume coordinates exist.
  def home_coordinates
    return nil if home_latitude.nil? || home_longitude.nil?

    [ home_latitude.to_f, home_longitude.to_f ]
  end

  def located?
    home_coordinates.present?
  end
end
```

- [ ] **Step 7: Add the user factory**

In `test/support/factories.rb`, add to the `Factories` module:

```ruby
  def create_user(email: nil, password: "password123", **extra)
    User.create!(email: email || "user#{SecureRandom.hex(4)}@example.test",
                 password:, **extra)
  end
```

- [ ] **Step 8: Enable Devise test helpers**

In `test/test_helper.rb`, after the `ActiveSupport::TestCase` block:

```ruby
module ActionDispatch
  class IntegrationTest
    include Devise::Test::IntegrationHelpers
  end
end
```

- [ ] **Step 9: Migrate and run the tests**

```bash
bin/rails db:migrate
bin/rails test test/models/user_test.rb
```

Expected: PASS, 7 runs.

- [ ] **Step 10: Commit**

```bash
git add -A
git commit -m "feat: add Devise authentication and user location fields"
```

---

## Task 5: Films::TitleNormalizer

**Files:**
- Create: `app/services/films/title_normalizer.rb`
- Create: `test/services/films/title_normalizer_test.rb`

**Interfaces:**
- Consumes: nothing (pure string function, no ActiveRecord)
- Produces:
  - `Films::TitleNormalizer::Result = Data.define(:title, :year, :tokens)`
  - `Films::TitleNormalizer.call(raw_title) -> Result` where `title` is a normalized `String`, `year` is `Integer | nil`, and `tokens` is an `Array<String>` of canonical decoration names in the order declared

This is the single most valuable unit in phase 1. The tokens it strips are
not waste: Task 8 turns them into `Release.kind` and Task 11 stores them as
`Showing#formats`.

- [ ] **Step 1: Write the failing test**

Create `test/services/films/title_normalizer_test.rb`:

```ruby
require "test_helper"

class Films::TitleNormalizerTest < ActiveSupport::TestCase
  def normalize(raw)
    Films::TitleNormalizer.call(raw)
  end

  # --- basic cleaning ---

  test "downcases and collapses whitespace" do
    assert_equal "the godfather part ii", normalize("  The   GODFATHER  Part II ").title
  end

  test "strips punctuation but keeps word boundaries" do
    assert_equal "dune part two", normalize("Dune: Part Two").title
    assert_equal "spider man no way home", normalize("Spider-Man: No Way Home").title
  end

  test "removes a leading article" do
    assert_equal "thing", normalize("The Thing").title
    assert_equal "quiet place", normalize("A Quiet Place").title
    assert_equal "american werewolf in london", normalize("An American Werewolf in London").title
  end

  test "keeps an article that is not leading" do
    assert_equal "shape of the water", normalize("The Shape of the Water").title
  end

  test "returns a blank title for a blank input rather than raising" do
    assert_equal "", normalize("").title
    assert_equal "", normalize(nil).title
  end

  # --- year extraction ---

  test "extracts a parenthesised year and removes it from the title" do
    result = normalize("VERTIGO (1958)")

    assert_equal "vertigo", result.title
    assert_equal 1958, result.year
  end

  test "extracts a year from square brackets" do
    assert_equal 1982, normalize("The Thing [1982]").year
  end

  test "does not treat a bare four digit number as a year" do
    # Review Focus 1: these are titles, not years.
    nineteen_seventeen = normalize("1917")
    assert_equal "1917", nineteen_seventeen.title
    assert_nil nineteen_seventeen.year

    odyssey = normalize("2001: A Space Odyssey")
    assert_equal "2001 a space odyssey", odyssey.title
    assert_nil odyssey.year
  end

  test "extracts a parenthesised year even when the title is also a number" do
    result = normalize("1917 (2019)")

    assert_equal "1917", result.title
    assert_equal 2019, result.year
  end

  test "ignores an implausible parenthesised year" do
    result = normalize("Some Film (1234)")

    assert_nil result.year
    assert_equal "some film 1234", result.title
  end

  # --- decoration tokens ---

  test "strips a 4K restoration and records the token" do
    result = normalize("VERTIGO (1958) – 4K Restoration")

    assert_equal "vertigo", result.title
    assert_equal 1958, result.year
    assert_equal [ "4K restoration" ], result.tokens
  end

  test "prefers the more specific 4K restoration token over bare 4K" do
    assert_equal [ "4K restoration" ], normalize("Heat 4K Restoration").tokens
    assert_equal [ "4K" ], normalize("Heat in 4K").tokens
  end

  test "strips an ordinal anniversary" do
    result = normalize("Vertigo 70th Anniversary")

    assert_equal "vertigo", result.title
    assert_equal [ "anniversary" ], result.tokens
  end

  test "strips a bare anniversary" do
    assert_equal [ "anniversary" ], normalize("Jaws Anniversary Screening").tokens
  end

  test "strips re-release in both spellings" do
    assert_equal [ "re-release" ], normalize("Heat (Re-Release)").tokens
    assert_equal [ "re-release" ], normalize("Heat Rerelease").tokens
  end

  test "strips format decorations" do
    assert_equal [ "70mm" ], normalize("Oppenheimer in 70mm").tokens
    assert_equal [ "70mm" ], normalize("Oppenheimer 70 mm").tokens
    assert_equal [ "IMAX" ], normalize("Dune IMAX").tokens
    assert_equal [ "Dolby" ], normalize("Wicked Dolby Atmos").tokens
  end

  test "strips accessibility and audience decorations" do
    assert_equal [ "subtitled" ], normalize("Anora Subtitled").tokens
    assert_equal [ "relaxed screening" ], normalize("Paddington Relaxed Screening").tokens
    assert_equal [ "parent & baby" ], normalize("Anora Parent & Baby").tokens
    assert_equal [ "parent & baby" ], normalize("Anora Parent and Baby").tokens
  end

  test "strips event decorations" do
    assert_equal [ "Q&A" ], normalize("Anora + Q&A with Sean Baker").tokens
    assert_equal [ "Q&A" ], normalize("Anora + Q & A").tokens
    assert_equal [ "preview" ], normalize("Wicked Preview").tokens
    assert_equal [ "single screening" ], normalize("Stalker Single Screening").tokens
  end

  test "strips cut and edition decorations" do
    assert_equal [ "director's cut" ], normalize("Blade Runner Director's Cut").tokens
    assert_equal [ "director's cut" ], normalize("Blade Runner Directors Cut").tokens
    assert_equal [ "extended edition" ], normalize("The Two Towers Extended Edition").tokens
  end

  test "records several tokens in declaration order" do
    result = normalize("Lawrence of Arabia (1962) – 4K Restoration in 70mm + Q&A")

    assert_equal "lawrence of arabia", result.title
    assert_equal 1962, result.year
    assert_equal [ "4K restoration", "70mm", "Q&A" ], result.tokens
  end

  test "deduplicates repeated tokens" do
    assert_equal [ "IMAX" ], normalize("Dune IMAX (IMAX)").tokens
  end

  test "strips trailing separators left behind by removal" do
    assert_equal "vertigo", normalize("Vertigo - 4K Restoration -").title
  end

  test "a title with no decorations yields no tokens" do
    assert_empty normalize("Anora").tokens
  end

  test "does not strip a decoration word that is part of a real title" do
    # "Preview" here is a standalone word, so stripping it is acceptable; but
    # a substring match must never fire.
    assert_equal "previewing the apocalypse", normalize("Previewing the Apocalypse").title
    assert_empty normalize("Previewing the Apocalypse").tokens
  end
end
```

- [ ] **Step 2: Run the test to verify it fails**

```bash
bin/rails test test/services/films/title_normalizer_test.rb
```

Expected: FAIL with `uninitialized constant Films`.

- [ ] **Step 3: Write the implementation**

Create `app/services/films/title_normalizer.rb`:

```ruby
module Films
  # Turns a raw chain-site title into a stable match key, a release year when
  # one is given explicitly, and the list of decorations it removed.
  #
  # The decorations are the point. "4K restoration", "70mm" and "Q&A" are how
  # the application knows a screening is special, so they are returned rather
  # than discarded. See Films::KindInference.
  module TitleNormalizer
    Result = Data.define(:title, :year, :tokens)

    # Earlier entries win, so more specific patterns must precede the general
    # ones they contain ("4K restoration" before "4K").
    DECORATIONS = [
      [ /\b4k\s+restorations?\b/,                       "4K restoration" ],
      [ /\b4k\b/,                                       "4K" ],
      [ /\bremastered\b/,                               "remastered" ],
      [ /\b\d+(?:st|nd|rd|th)\s+anniversary\b/,         "anniversary" ],
      [ /\banniversar(?:y|ies)\b/,                      "anniversary" ],
      [ /\bre-?releases?\b/,                            "re-release" ],
      [ /\bdirector'?s\s+cut\b/,                        "director's cut" ],
      [ /\bextended\s+edition\b/,                       "extended edition" ],
      [ /\b70\s*mm\b/,                                  "70mm" ],
      [ /\bimax\b/,                                     "IMAX" ],
      [ /\bdolby(?:\s+atmos)?\b/,                       "Dolby" ],
      [ /\bsingle\s+screenings?\b/,                     "single screening" ],
      [ /\bsubtitled\b/,                                "subtitled" ],
      [ /\brelaxed\s+screenings?\b/,                    "relaxed screening" ],
      [ /\bparent\s*(?:&|and)\s*baby\b/,                "parent & baby" ],
      [ /\bq\s*&\s*a\b/,                                "Q&A" ],
      [ /\bpreviews?\b/,                                "preview" ],
      [ /\bscreenings?\b/,                              nil ],
      [ /\bwith\s+.+\z/,                                nil ]
    ].freeze

    LEADING_ARTICLE = /\A(?:the|a|an)\s+/
    PLAUSIBLE_YEARS = (1888..(Date.current.year + 2))

    class << self
      def call(raw_title)
        working = raw_title.to_s.downcase
        year, working = extract_year(working)
        tokens, working = extract_tokens(working)

        Result.new(title: finalize(working), year: year, tokens: tokens)
      end

      private

      # Only a bracketed year is trusted. A bare four-digit number is far more
      # likely to be the title itself ("1917", "2001: A Space Odyssey").
      def extract_year(working)
        found = nil

        stripped = working.gsub(/[\(\[]\s*((?:18|19|20)\d{2})\s*[\)\]]/) do
          candidate = Regexp.last_match(1).to_i
          if PLAUSIBLE_YEARS.cover?(candidate)
            found = candidate
            " "
          else
            Regexp.last_match(0)
          end
        end

        [ found, stripped ]
      end

      def extract_tokens(working)
        tokens = []

        DECORATIONS.each do |pattern, name|
          next unless working.match?(pattern)

          tokens << name if name
          working = working.gsub(pattern, " ")
        end

        [ tokens.uniq, working ]
      end

      def finalize(working)
        working
          .gsub(/[^a-z0-9]+/, " ")
          .squeeze(" ")
          .strip
          .sub(LEADING_ARTICLE, "")
          .strip
      end
    end
  end
end
```

Two notes on the decoration list, both deliberate:

- Entries with a `nil` name are removed without being recorded. `screening`
  is noise on its own, and a trailing `with <names>` is a Q&A guest list.
- `/\bq\s*&\s*a\b/` runs before punctuation is stripped, because stripping
  `&` first would leave `q a` and make the pattern unrecognisable.

- [ ] **Step 4: Run the test to verify it passes**

```bash
bin/rails test test/services/films/title_normalizer_test.rb
```

Expected: PASS, 26 runs. Expect to iterate on pattern order here — when a
case fails, fix the `DECORATIONS` order or pattern, never the assertion.

- [ ] **Step 5: Commit**

```bash
git add app/services/films test/services/films
git commit -m "feat: add title normalizer extracting year and decoration tokens"
```

---

## Task 6: Film and FilmAlias

**Files:**
- Create: `db/migrate/*_create_films.rb`, `db/migrate/*_create_film_aliases.rb`
- Create: `app/models/film.rb`, `app/models/film_alias.rb`
- Create: `test/models/film_test.rb`, `test/models/film_alias_test.rb`
- Modify: `test/support/factories.rb`

**Interfaces:**
- Consumes: `Films::TitleNormalizer.call` (Task 5)
- Produces:
  - `Film` with `title`, `normalized_title`, `year`, `runtime_minutes`, `certificate`, `tmdb_id`, `synopsis`; `normalized_title` maintained from `title` on save
  - `FilmAlias` with `film` (nullable), `raw_title`, `source_chain` (nullable), `confidence`; scope `unmatched`
  - `create_film(...)` factory

- [ ] **Step 1: Write the failing tests**

Create `test/models/film_test.rb`:

```ruby
require "test_helper"

class FilmTest < ActiveSupport::TestCase
  test "requires a title" do
    film = Film.new

    assert_not film.valid?
    assert_includes film.errors.attribute_names, :title
  end

  test "derives normalized_title from title on save" do
    film = create_film(title: "The Thing")

    assert_equal "thing", film.normalized_title
  end

  test "updates normalized_title when the title changes" do
    film = create_film(title: "The Thing")
    film.update!(title: "Vertigo")

    assert_equal "vertigo", film.normalized_title
  end

  test "normalized_title is unique per year" do
    create_film(title: "The Thing", year: 1982)

    same_year = Film.new(title: "Thing", year: 1982)
    assert_not same_year.valid?
    assert_includes same_year.errors.attribute_names, :normalized_title

    other_year = Film.new(title: "The Thing", year: 2011)
    assert other_year.valid?
  end

  test "two films with the same normalized title and no year collide" do
    create_film(title: "Heat", year: nil)
    duplicate = Film.new(title: "Heat", year: nil)

    assert_not duplicate.valid?
  end

  test "year must be plausible when given" do
    assert_not Film.new(title: "X", year: 1300).valid?
    assert Film.new(title: "X", year: 1958).valid?
    assert Film.new(title: "X", year: nil).valid?
  end

  test "tmdb_id is unique when present" do
    create_film(title: "Anora", tmdb_id: 1064213)
    duplicate = Film.new(title: "Other", tmdb_id: 1064213)

    assert_not duplicate.valid?
  end

  test "several films may have no tmdb_id" do
    create_film(title: "No TMDB A", year: 1990)

    assert Film.new(title: "No TMDB B", year: 1991).valid?
  end
end
```

Create `test/models/film_alias_test.rb`:

```ruby
require "test_helper"

class FilmAliasTest < ActiveSupport::TestCase
  test "requires a raw_title" do
    record = FilmAlias.new

    assert_not record.valid?
    assert_includes record.errors.attribute_names, :raw_title
  end

  test "is valid with no film, representing an unresolved title" do
    record = FilmAlias.new(raw_title: "Mystery Film", source_chain: create_chain)

    assert record.valid?
    assert record.save
    assert_nil record.film
  end

  test "raw_title is unique per source chain and reusable across chains" do
    picturehouse = create_chain(slug: "picturehouse")
    curzon = create_chain(slug: "curzon")
    FilmAlias.create!(raw_title: "VERTIGO (1958)", source_chain: picturehouse)

    cross_chain = FilmAlias.new(raw_title: "VERTIGO (1958)", source_chain: curzon)
    assert cross_chain.valid?

    same_chain = FilmAlias.new(raw_title: "VERTIGO (1958)", source_chain: picturehouse)
    assert_not same_chain.valid?
    assert_includes same_chain.errors.attribute_names, :raw_title
  end

  test "raw_title is unique among chainless aliases" do
    FilmAlias.create!(raw_title: "VERTIGO", source_chain: nil)
    duplicate = FilmAlias.new(raw_title: "VERTIGO", source_chain: nil)

    assert_not duplicate.valid?
  end

  test "unmatched scope returns only aliases with no film" do
    film = create_film(title: "Vertigo", year: 1958)
    chain = create_chain
    matched = FilmAlias.create!(raw_title: "VERTIGO (1958)", film: film, source_chain: chain)
    unmatched = FilmAlias.create!(raw_title: "Who Knows", source_chain: chain)

    assert_equal [ unmatched ], FilmAlias.unmatched.to_a
    assert_equal [ matched ], FilmAlias.matched.to_a
  end

  test "confidence defaults to zero and is bounded" do
    record = FilmAlias.create!(raw_title: "X", source_chain: create_chain)

    assert_equal 0.0, record.confidence
    assert_not FilmAlias.new(raw_title: "Y", confidence: 1.5).valid?
    assert_not FilmAlias.new(raw_title: "Y", confidence: -0.1).valid?
  end
end
```

- [ ] **Step 2: Run the tests to verify they fail**

```bash
bin/rails test test/models/film_test.rb test/models/film_alias_test.rb
```

Expected: FAIL with `uninitialized constant FilmTest::Film`.

- [ ] **Step 3: Generate the migrations**

```bash
bin/rails generate migration CreateFilms
bin/rails generate migration CreateFilmAliases
```

Films migration body:

```ruby
class CreateFilms < ActiveRecord::Migration[8.1]
  def change
    create_table :films do |t|
      t.string :title, null: false
      t.string :normalized_title, null: false
      t.integer :year
      t.integer :runtime_minutes
      t.string :certificate
      t.integer :tmdb_id
      t.text :synopsis

      t.timestamps
    end

    # NULLs are distinct in Postgres unique indexes, so films with an unknown
    # year need the partial index below to stay deduplicated.
    add_index :films, [ :normalized_title, :year ], unique: true, where: "year IS NOT NULL"
    add_index :films, :normalized_title, unique: true, where: "year IS NULL"
    add_index :films, :tmdb_id, unique: true, where: "tmdb_id IS NOT NULL"
    add_index :films, :normalized_title, using: :gin, opclass: :gin_trgm_ops,
              name: "index_films_on_normalized_title_trgm"
  end
end
```

The trigram GIN index is what makes Task 7's similarity search fast; it
requires the `pg_trgm` extension from Task 1.

Film aliases migration body:

```ruby
class CreateFilmAliases < ActiveRecord::Migration[8.1]
  def change
    create_table :film_aliases do |t|
      t.references :film, foreign_key: true
      t.references :source_chain, foreign_key: { to_table: :chains }
      t.string :raw_title, null: false
      t.decimal :confidence, precision: 4, scale: 3, null: false, default: 0.0

      t.timestamps
    end

    add_index :film_aliases, [ :raw_title, :source_chain_id ], unique: true,
              where: "source_chain_id IS NOT NULL"
    add_index :film_aliases, :raw_title, unique: true, where: "source_chain_id IS NULL"
  end
end
```

- [ ] **Step 4: Write the models**

Create `app/models/film.rb`:

```ruby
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
```

`has_many :film_aliases, dependent: :nullify` is intentional: destroying a
film should leave its aliases behind as unmatched rather than losing the
record that a chain ever used those strings.

Create `app/models/film_alias.rb`:

```ruby
class FilmAlias < ApplicationRecord
  belongs_to :film, optional: true
  belongs_to :source_chain, class_name: "Chain", optional: true

  validates :raw_title, presence: true,
            uniqueness: { scope: :source_chain_id, case_sensitive: true }
  validates :confidence,
            numericality: { greater_than_or_equal_to: 0, less_than_or_equal_to: 1 }

  scope :unmatched, -> { where(film_id: nil) }
  scope :matched, -> { where.not(film_id: nil) }
end
```

- [ ] **Step 5: Add the film factory**

In `test/support/factories.rb`:

```ruby
  def create_film(title: "Vertigo", year: 1958, **extra)
    Film.create!(title:, year:, **extra)
  end
```

- [ ] **Step 6: Migrate and run the tests**

```bash
bin/rails db:migrate
bin/rails test test/models
```

Expected: PASS, 28 runs.

- [ ] **Step 7: Commit**

```bash
git add -A
git commit -m "feat: add Film and FilmAlias models"
```
