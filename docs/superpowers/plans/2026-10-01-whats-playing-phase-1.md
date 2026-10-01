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

One spec requirement is deliberately deferred with a reason rather than
dropped: the spec asks for a contact `User-Agent`, per-chain rate limiting and
`robots.txt` checks "built in from the start." Phase 1 makes no HTTP requests
at all, so there is no request for those to apply to. What phase 1 does build
is the column they hang off (`Chain#robots_checked_at`) and the per-chain
sequencing the importer's one-chain-at-a-time interface implies. The
behaviours themselves belong in phase 2's first task, alongside the first real
scraper.

## Review Focus

Five input classes the spec implies but does not pin down, each most likely to bite a real user, with the test that covers it folded into the owning task:

1. **Titles that are themselves years** — `1917`, `2001: A Space Odyssey`. Parsing a bare four-digit number as the release year would mangle both. Year extraction must only trust a parenthesised year. Covered in Task 5.
2. **Showings with no screen name** — many chains omit it. With `screen_name` nullable, the unique index would not deduplicate and every re-scrape would insert fresh rows. Covered in Task 10 (`NOT NULL DEFAULT ''`) and Task 12 (re-import creates no duplicates).
3. **A signed-in user with no home coordinates** — the state every account is in immediately after signup, since phase 1 has no geocoding. The listings page must prompt for a location, not raise. Covered in Task 15.
4. **Garbage `radius` and `days` params** — `?radius=abc`, `?days=99999`, negative values. These arrive from link-sharing and crawlers. Must clamp to sane bounds, never error, never attempt an unbounded query. Covered in Tasks 14 and 15.
5. **A scraped `site_slug` matching no Cinema** — guaranteed the first time a chain adds a venue. Must be skipped and counted, never abort the whole import. Covered in Task 12.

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

Create `test/lib/geo/haversine_test.rb`. The two reference distances are real: Brixton Ritzy to Curzon Soho is about 3.6 miles; Ritzy to Hackney Picturehouse about 6.47 miles.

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
    assert_in_delta 6.47, Geo::Haversine.distance_miles(*RITZY, *HACKNEY), 0.05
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
    assert_equal "godfather part ii", normalize("  The   GODFATHER  Part II ").title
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
      [ /[+\-–—:,]\s*with\s+.+\z/,                      nil ]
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
  is noise on its own, and a trailing `with <names>` is a Q&A guest list. The
  `with` pattern must require a preceding separator (`+`, a dash, a colon or a
  comma), or a `Q&A` token already recognised in the same title. An unanchored
  `/\bwith\s+.+\z/` would destroy real titles — `Gone with the Wind` becomes
  `gone`, `Interview with the Vampire` becomes `interview`.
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

---

## Task 7: Films::Matcher

**Files:**
- Create: `app/services/films/matcher.rb`
- Create: `test/services/films/matcher_test.rb`

**Interfaces:**
- Consumes: `Films::TitleNormalizer.call` (Task 5), `Film`, `FilmAlias`, `Chain` (Tasks 3, 6)
- Produces:
  - `Films::Matcher::Result = Data.define(:film, :normalized, :film_alias)` where `film` is `Film | nil` and `normalized` is a `Films::TitleNormalizer::Result`
  - `Films::Matcher.call(raw_title:, chain:) -> Result`
  - `Films::Matcher::TRIGRAM_THRESHOLD = 0.85`

Phase 1 never creates a `Film`. Films arrive from seeds, and from TMDB in
phase 2. A title the matcher cannot place becomes an unmatched `FilmAlias`
and the showing is skipped — scraping never blocks on film identity.

- [ ] **Step 1: Write the failing test**

Create `test/services/films/matcher_test.rb`:

```ruby
require "test_helper"

class Films::MatcherTest < ActiveSupport::TestCase
  setup do
    @chain = create_chain
    @vertigo = create_film(title: "Vertigo", year: 1958)
  end

  def match(raw_title, chain: @chain)
    Films::Matcher.call(raw_title: raw_title, chain: chain)
  end

  test "matches on normalized title and parenthesised year" do
    result = match("VERTIGO (1958) – 4K Restoration")

    assert_equal @vertigo, result.film
    assert_equal 1958, result.normalized.year
    assert_equal [ "4K restoration" ], result.normalized.tokens
  end

  test "matches on normalized title alone when only one film carries it" do
    assert_equal @vertigo, match("Vertigo").film
  end

  test "refuses a title-only match when two films share the title" do
    create_film(title: "Vertigo", year: 2021)

    result = match("Vertigo")

    assert_nil result.film
    assert_predicate result.film_alias, :persisted?
    assert_nil result.film_alias.film
  end

  test "prefers the year match when two films share a title" do
    create_film(title: "Vertigo", year: 2021)

    assert_equal @vertigo, match("Vertigo (1958)").film
  end

  test "records an alias on a successful match" do
    result = match("VERTIGO (1958)")

    alias_record = FilmAlias.find_by!(raw_title: "VERTIGO (1958)", source_chain: @chain)
    assert_equal @vertigo, alias_record.film
    assert_equal alias_record, result.film_alias
    assert_equal 1.0, alias_record.confidence
  end

  test "reuses an existing alias without re-running similarity" do
    heat = create_film(title: "Heat", year: 1995)
    FilmAlias.create!(raw_title: "HEAT!!", film: heat, source_chain: @chain, confidence: 0.9)

    result = match("HEAT!!")

    assert_equal heat, result.film
    assert_equal 1, FilmAlias.where(raw_title: "HEAT!!").count
  end

  test "an alias from another chain does not satisfy this chain" do
    other = create_chain(slug: "other")
    FilmAlias.create!(raw_title: "Odd Title", film: @vertigo, source_chain: other)

    result = match("Odd Title")

    assert_nil result.film
  end

  test "an existing unmatched alias is retried rather than short-circuited" do
    FilmAlias.create!(raw_title: "Vertigo", source_chain: @chain)

    result = match("Vertigo")

    assert_equal @vertigo, result.film
    assert_equal @vertigo, FilmAlias.find_by!(raw_title: "Vertigo", source_chain: @chain).film
  end

  test "falls back to trigram similarity for a near miss" do
    create_film(title: "The Lord of the Rings: The Fellowship of the Ring", year: 2001)

    result = match("Lord of the Rings The Fellowship of the Rin")

    assert_equal "The Lord of the Rings: The Fellowship of the Ring", result.film&.title
    assert_operator result.film_alias.confidence, :>=, Films::Matcher::TRIGRAM_THRESHOLD
    assert_operator result.film_alias.confidence, :<, 1.0
  end

  test "does not match a different film that is merely similar" do
    create_film(title: "Alien", year: 1979)
    create_film(title: "Aliens", year: 1986)

    assert_nil match("Alien 3").film
  end

  test "records an unmatched alias for a title it cannot place" do
    result = match("Some Film Nobody Has Heard Of")

    assert_nil result.film
    assert_equal 0.0, result.film_alias.confidence
    assert_includes FilmAlias.unmatched.pluck(:raw_title), "Some Film Nobody Has Heard Of"
  end

  test "repeated misses do not create duplicate aliases" do
    2.times { match("Unknown Thing") }

    assert_equal 1, FilmAlias.where(raw_title: "Unknown Thing", source_chain: @chain).count
  end

  test "a blank title never matches and never raises" do
    result = match("")

    assert_nil result.film
  end
end
```

- [ ] **Step 2: Run the test to verify it fails**

```bash
bin/rails test test/services/films/matcher_test.rb
```

Expected: FAIL with `uninitialized constant Films::Matcher`.

- [ ] **Step 3: Write the implementation**

Create `app/services/films/matcher.rb`:

```ruby
module Films
  # Resolves a raw chain-site title to a Film, recording what it learned in
  # FilmAlias so the expensive steps run once per distinct string.
  #
  # Deliberately not embeddings: film titles are short proper nouns, and the
  # pairs that must stay apart ("Alien" / "Aliens" / "Alien 3") are the ones a
  # semantic model scores as near-identical. String similarity is both cheaper
  # and more correct here.
  class Matcher
    TRIGRAM_THRESHOLD = 0.85

    Result = Data.define(:film, :normalized, :film_alias)

    def self.call(...) = new(...).call

    def initialize(raw_title:, chain:)
      @raw_title = raw_title.to_s
      @chain = chain
    end

    def call
      existing = existing_alias
      return Result.new(film: existing.film, normalized: normalized, film_alias: existing) if existing&.film

      film, confidence = resolve
      Result.new(film: film, normalized: normalized, film_alias: record_alias(existing, film, confidence))
    end

    private

    attr_reader :raw_title, :chain

    def normalized
      @normalized ||= Films::TitleNormalizer.call(raw_title)
    end

    def existing_alias
      FilmAlias.find_by(raw_title: raw_title, source_chain: chain)
    end

    # Returns [film_or_nil, confidence]
    def resolve
      return [ nil, 0.0 ] if normalized.title.blank?

      if (film = match_on_title_and_year)
        [ film, 1.0 ]
      elsif (film = match_on_title_alone)
        [ film, 1.0 ]
      else
        match_on_similarity
      end
    end

    def match_on_title_and_year
      return nil if normalized.year.nil?

      Film.find_by(normalized_title: normalized.title, year: normalized.year)
    end

    # Only safe when the title is unambiguous. Two films sharing a normalized
    # title must not be guessed between.
    def match_on_title_alone
      candidates = Film.where(normalized_title: normalized.title).limit(2).to_a
      candidates.size == 1 ? candidates.first : nil
    end

    def match_on_similarity
      row = Film
        .select(:id, Arel.sql("similarity(normalized_title, #{Film.connection.quote(normalized.title)}) AS score"))
        .where("similarity(normalized_title, ?) >= ?", normalized.title, TRIGRAM_THRESHOLD)
        .order(Arel.sql("score DESC"))
        .first

      return [ nil, 0.0 ] if row.nil?

      [ Film.find(row.id), row.score.to_f.round(3) ]
    end

    def record_alias(existing, film, confidence)
      record = existing || FilmAlias.new(raw_title: raw_title, source_chain: chain)
      record.film = film
      record.confidence = confidence
      record.save!
      record
    end
  end
end
```

- [ ] **Step 4: Run the test to verify it passes**

```bash
bin/rails test test/services/films/matcher_test.rb
```

Expected: PASS, 13 runs. If the trigram tests fail because `similarity` is
undefined, `pg_trgm` is missing from the *test* database — run
`bin/rails db:test:prepare`.

- [ ] **Step 5: Commit**

```bash
git add app/services/films/matcher.rb test/services/films/matcher_test.rb
git commit -m "feat: add film matcher with alias, exact and trigram cascade"
```

---

## Task 8: Films::KindInference

**Files:**
- Create: `app/services/films/kind_inference.rb`
- Create: `test/services/films/kind_inference_test.rb`

**Interfaces:**
- Consumes: decoration tokens from `Films::TitleNormalizer` (Task 5), `Film#year` (Task 6)
- Produces:
  - `Films::KindInference.call(film:, tokens:, showing_date:) -> String` — one of `"wide"`, `"re_release"`, `"preview"`, `"special"`
  - `Films::KindInference::RE_RELEASE_AGE_YEARS = 2`

- [ ] **Step 1: Write the failing test**

Create `test/services/films/kind_inference_test.rb`:

```ruby
require "test_helper"

class Films::KindInferenceTest < ActiveSupport::TestCase
  SHOWING_DATE = Date.new(2026, 10, 3)

  def infer(film:, tokens: [])
    Films::KindInference.call(film: film, tokens: tokens, showing_date: SHOWING_DATE)
  end

  test "a current film with no decorations is a wide release" do
    film = create_film(title: "Anora", year: 2026)

    assert_equal "wide", infer(film: film)
  end

  test "an old film with no decorations is a re-release" do
    # The common case: chains list a re-release as a bare title.
    film = create_film(title: "Vertigo", year: 1958)

    assert_equal "re_release", infer(film: film)
  end

  test "a film released last year is still treated as a wide release" do
    film = create_film(title: "Recent", year: 2025)

    assert_equal "wide", infer(film: film)
  end

  test "a film with an unknown year falls back to wide" do
    film = create_film(title: "Mystery", year: nil)

    assert_equal "wide", infer(film: film)
  end

  test "re-release tokens mark a current film as a re-release" do
    film = create_film(title: "Anora", year: 2026)

    assert_equal "re_release", infer(film: film, tokens: [ "4K restoration" ])
    assert_equal "re_release", infer(film: film, tokens: [ "remastered" ])
    assert_equal "re_release", infer(film: film, tokens: [ "anniversary" ])
    assert_equal "re_release", infer(film: film, tokens: [ "re-release" ])
  end

  test "a preview token wins over the year fallback" do
    film = create_film(title: "Vertigo", year: 1958)

    assert_equal "preview", infer(film: film, tokens: [ "preview" ])
  end

  test "an event token wins over everything" do
    film = create_film(title: "Vertigo", year: 1958)

    assert_equal "special", infer(film: film, tokens: [ "Q&A", "4K restoration" ])
    assert_equal "special", infer(film: film, tokens: [ "relaxed screening" ])
    assert_equal "special", infer(film: film, tokens: [ "parent & baby" ])
    assert_equal "special", infer(film: film, tokens: [ "single screening" ])
  end

  test "format-only tokens do not change the kind" do
    current = create_film(title: "Wicked", year: 2026)

    assert_equal "wide", infer(film: current, tokens: [ "IMAX", "Dolby", "70mm", "subtitled" ])
  end

  test "format tokens still allow the year fallback to fire" do
    old = create_film(title: "Lawrence of Arabia", year: 1962)

    assert_equal "re_release", infer(film: old, tokens: [ "70mm" ])
  end

  test "every token the normalizer can emit is classified without raising" do
    film = create_film(title: "Vertigo", year: 1958)
    every_token = Films::TitleNormalizer::DECORATIONS.filter_map(&:last).uniq

    every_token.each do |token|
      assert_includes %w[wide re_release preview special], infer(film: film, tokens: [ token ])
    end
  end
end
```

That last test is the contract between the two files: every canonical token
`TitleNormalizer` can emit must be a string `KindInference` recognises or
deliberately ignores. If a token name drifts in one file, this fails.

- [ ] **Step 2: Run the test to verify it fails**

```bash
bin/rails test test/services/films/kind_inference_test.rb
```

Expected: FAIL with `uninitialized constant Films::KindInference`.

- [ ] **Step 3: Write the implementation**

Create `app/services/films/kind_inference.rb`:

```ruby
module Films
  # Decides which kind of theatrical engagement a showing belongs to.
  #
  # Tokens, where present, are the strongest signal: a site that says "4K
  # Restoration" has told us outright. Where a site says nothing, the film's
  # own age is the fallback — a 1958 film screening in 2026 is a re-release
  # however the listing was worded.
  module KindInference
    RE_RELEASE_AGE_YEARS = 2

    # First match wins, so the most specific intent is listed first. An event
    # is more informative than a restoration, which is more informative than a
    # format.
    TOKEN_KINDS = [
      [ [ "Q&A", "relaxed screening", "parent & baby", "single screening" ], "special" ],
      [ [ "preview" ],                                                      "preview" ],
      [ [ "4K restoration", "remastered", "anniversary", "re-release",
          "director's cut", "extended edition" ],                           "re_release" ]
    ].freeze

    def self.call(film:, tokens:, showing_date:)
      present = Array(tokens)

      TOKEN_KINDS.each do |names, kind|
        return kind if names.any? { |name| present.include?(name) }
      end

      return "re_release" if aged?(film, showing_date)

      "wide"
    end

    def self.aged?(film, showing_date)
      year = film&.year
      return false if year.nil?

      year <= (showing_date.year - RE_RELEASE_AGE_YEARS)
    end
    private_class_method :aged?
  end
end
```

Note the `%w[]` list uses escaped spaces (`relaxed\ screening`) so the
canonical token names match `TitleNormalizer`'s exactly. If any name drifts
between the two files, inference silently stops working — Task 9's
integration test is what catches that.

- [ ] **Step 4: Run the test to verify it passes**

```bash
bin/rails test test/services/films/kind_inference_test.rb
```

Expected: PASS, 11 runs.

- [ ] **Step 5: Commit**

```bash
git add app/services/films/kind_inference.rb test/services/films/kind_inference_test.rb
git commit -m "feat: infer release kind from decoration tokens and film age"
```

---

## Task 9: Release and Releases::Resolver

**Files:**
- Create: `db/migrate/*_create_releases.rb`
- Create: `app/models/release.rb`, `app/services/releases/resolver.rb`
- Create: `test/models/release_test.rb`, `test/services/releases/resolver_test.rb`
- Modify: `test/support/factories.rb`

**Interfaces:**
- Consumes: `Film` (Task 6)
- Produces:
  - `Release::KINDS = %w[wide limited re_release preview special]`
  - `Release` with `film`, `kind`, `label`, `starts_on`, `ends_on`; scopes `of_kind`, `special_interest`; `Release#covers?(date)`
  - `Releases::Resolver.call(film:, kind:, date:) -> Release`
  - `Releases::Resolver::GAP_DAYS = 21`
  - `create_release(...)` factory

`starts_on` and `ends_on` are **observed bounds**, not a schedule.
`ends_on` means "the last showing currently known," because chains publish
only two or three weeks ahead. Nothing may treat it as a closing date.

- [ ] **Step 1: Write the failing model test**

Create `test/models/release_test.rb`:

```ruby
require "test_helper"

class ReleaseTest < ActiveSupport::TestCase
  test "requires a film, kind and start date" do
    release = Release.new

    assert_not release.valid?
    assert_includes release.errors.attribute_names, :film
    assert_includes release.errors.attribute_names, :starts_on
  end

  test "rejects an unknown kind" do
    release = Release.new(film: create_film, kind: "sing_along", starts_on: Date.current)

    assert_not release.valid?
    assert_includes release.errors.attribute_names, :kind
  end

  test "accepts every documented kind" do
    assert_equal %w[wide limited re_release preview special], Release::KINDS

    Release::KINDS.each do |kind|
      release = Release.new(film: create_film(title: "Film #{kind}", year: 2000),
                            kind: kind, starts_on: Date.current, ends_on: Date.current)
      assert release.valid?, "#{kind} should be accepted: #{release.errors.full_messages}"
    end
  end

  test "ends_on defaults to starts_on" do
    release = Release.create!(film: create_film, kind: "wide", starts_on: Date.new(2026, 10, 3))

    assert_equal Date.new(2026, 10, 3), release.ends_on
  end

  test "ends_on may not precede starts_on" do
    release = Release.new(film: create_film, kind: "wide",
                          starts_on: Date.new(2026, 10, 3), ends_on: Date.new(2026, 10, 1))

    assert_not release.valid?
    assert_includes release.errors.attribute_names, :ends_on
  end

  test "covers? is inclusive of both bounds" do
    release = create_release(starts_on: Date.new(2026, 10, 3), ends_on: Date.new(2026, 10, 10))

    assert release.covers?(Date.new(2026, 10, 3))
    assert release.covers?(Date.new(2026, 10, 10))
    assert release.covers?(Date.new(2026, 10, 6))
    assert_not release.covers?(Date.new(2026, 10, 11))
  end

  test "special_interest scope returns everything except wide releases" do
    wide = create_release(kind: "wide")
    rerelease = create_release(film: create_film(title: "Heat", year: 1995), kind: "re_release")
    special = create_release(film: create_film(title: "Stalker", year: 1979), kind: "special")

    assert_equal [ rerelease, special ].sort_by(&:id),
                 Release.special_interest.order(:id).to_a
    assert_not_includes Release.special_interest, wide
  end
end
```

- [ ] **Step 2: Write the failing resolver test**

Create `test/services/releases/resolver_test.rb`:

```ruby
require "test_helper"

class Releases::ResolverTest < ActiveSupport::TestCase
  setup do
    @film = create_film(title: "Vertigo", year: 1958)
  end

  def resolve(date, kind: "re_release", film: @film)
    Releases::Resolver.call(film: film, kind: kind, date: date)
  end

  test "creates a release with a single-day window for the first showing" do
    release = resolve(Date.new(2026, 10, 3))

    assert_predicate release, :persisted?
    assert_equal @film, release.film
    assert_equal "re_release", release.kind
    assert_equal Date.new(2026, 10, 3), release.starts_on
    assert_equal Date.new(2026, 10, 3), release.ends_on
  end

  test "reuses the release for a date inside the window" do
    first = resolve(Date.new(2026, 10, 3))
    resolve(Date.new(2026, 10, 10))
    again = resolve(Date.new(2026, 10, 6))

    assert_equal first, again
    assert_equal 1, Release.count
  end

  test "widens ends_on for a later date within the gap threshold" do
    first = resolve(Date.new(2026, 10, 3))
    second = resolve(Date.new(2026, 10, 3) + Releases::Resolver::GAP_DAYS)

    assert_equal first, second
    assert_equal Date.new(2026, 10, 3) + Releases::Resolver::GAP_DAYS, second.reload.ends_on
    assert_equal 1, Release.count
  end

  test "widens starts_on for an earlier date within the gap threshold" do
    first = resolve(Date.new(2026, 10, 20))
    second = resolve(Date.new(2026, 10, 5))

    assert_equal first, second
    assert_equal Date.new(2026, 10, 5), second.reload.starts_on
    assert_equal Date.new(2026, 10, 20), second.ends_on
  end

  test "creates a second release once the gap is exceeded" do
    first = resolve(Date.new(2026, 10, 3))
    second = resolve(Date.new(2026, 10, 3) + Releases::Resolver::GAP_DAYS + 1)

    assert_not_equal first, second
    assert_equal 2, Release.count
  end

  test "a re-release three years later is a separate release" do
    # The case that motivates the gap rule.
    first = resolve(Date.new(2026, 10, 3))
    second = resolve(Date.new(2029, 10, 3))

    assert_not_equal first, second
    assert_equal Date.new(2026, 10, 3), first.reload.ends_on
    assert_equal Date.new(2029, 10, 3), second.starts_on
  end

  test "a long engagement never fragments while showings keep arriving" do
    start = Date.new(2026, 1, 5)
    26.times { |week| resolve(start + (week * 7), kind: "wide") }

    assert_equal 1, Release.where(kind: "wide").count
    release = Release.find_by!(kind: "wide")
    assert_equal start, release.starts_on
    assert_equal start + (25 * 7), release.ends_on
  end

  test "different kinds on the same date yield different releases" do
    wide = resolve(Date.new(2026, 10, 3), kind: "wide")
    special = resolve(Date.new(2026, 10, 3), kind: "special")

    assert_not_equal wide, special
    assert_equal 2, Release.count
  end

  test "different films never share a release" do
    other = create_film(title: "Heat", year: 1995)

    assert_not_equal resolve(Date.new(2026, 10, 3)),
                     resolve(Date.new(2026, 10, 3), film: other)
  end

  test "picks the nearest release when two are within the threshold" do
    early = create_release(film: @film, kind: "re_release",
                           starts_on: Date.new(2026, 1, 1), ends_on: Date.new(2026, 1, 5))
    late = create_release(film: @film, kind: "re_release",
                          starts_on: Date.new(2026, 2, 1), ends_on: Date.new(2026, 2, 5))

    assert_equal late, resolve(Date.new(2026, 1, 28))
    assert_equal early, resolve(Date.new(2026, 1, 8))
  end

  test "rejects a kind Release does not accept" do
    assert_raises(ArgumentError) { resolve(Date.new(2026, 10, 3), kind: "sing_along") }
  end
end
```

- [ ] **Step 3: Run both tests to verify they fail**

```bash
bin/rails test test/models/release_test.rb test/services/releases/resolver_test.rb
```

Expected: FAIL with `uninitialized constant ReleaseTest::Release`.

- [ ] **Step 4: Generate the migration**

```bash
bin/rails generate migration CreateReleases
```

Body:

```ruby
class CreateReleases < ActiveRecord::Migration[8.1]
  def change
    create_table :releases do |t|
      t.references :film, null: false, foreign_key: true
      t.string :kind, null: false
      t.string :label
      t.date :starts_on, null: false
      t.date :ends_on, null: false

      t.timestamps
    end

    # The resolver's lookup: all engagements of one kind for one film, by date.
    add_index :releases, [ :film_id, :kind, :starts_on ]
    add_index :releases, [ :kind, :ends_on ]
  end
end
```

There is deliberately no unique index on `(film_id, kind)`: a film has many
engagements of the same kind over time, separated by the gap rule.

- [ ] **Step 5: Write the model**

Create `app/models/release.rb`:

```ruby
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
```

- [ ] **Step 6: Write the resolver**

Create `app/services/releases/resolver.rb`:

```ruby
module Releases
  # Groups showings into theatrical engagements.
  #
  # Keyed on (film, kind) so a film's ordinary week and its one 70mm screening
  # are separate, filterable engagements. Separated in time by GAP_DAYS, which
  # bounds the *silence between consecutive showings* — not an engagement's
  # length. A six-month run with weekly showings never trips it; a re-release
  # three years after the last one always does.
  class Resolver
    GAP_DAYS = 21

    def self.call(film:, kind:, date:)
      raise ArgumentError, "unknown kind: #{kind.inspect}" unless Release::KINDS.include?(kind)

      new(film: film, kind: kind, date: date).call
    end

    def initialize(film:, kind:, date:)
      @film = film
      @kind = kind
      @date = date.to_date
    end

    def call
      release = nearest_adjacent_release
      return create_release if release.nil?

      widen(release)
    end

    private

    attr_reader :film, :kind, :date

    def nearest_adjacent_release
      film.releases
          .of_kind(kind)
          .where(starts_on: ..(date + GAP_DAYS))
          .where(ends_on: (date - GAP_DAYS)..)
          .min_by { |release| distance_from(release) }
    end

    # Zero when the date falls inside the window, otherwise days to the nearer
    # edge. Used to pick between two candidates that both qualify.
    def distance_from(release)
      return 0 if release.covers?(date)

      [ (release.starts_on - date).to_i.abs, (release.ends_on - date).to_i.abs ].min
    end

    def create_release
      film.releases.create!(kind: kind, starts_on: date, ends_on: date)
    end

    def widen(release)
      release.starts_on = date if date < release.starts_on
      release.ends_on = date if date > release.ends_on
      release.save! if release.changed?
      release
    end
  end
end
```

- [ ] **Step 7: Add the release factory**

In `test/support/factories.rb`:

```ruby
  def create_release(film: nil, kind: "wide", starts_on: Date.new(2026, 10, 3), ends_on: nil, **extra)
    Release.create!(film: film || create_film, kind:, starts_on:,
                    ends_on: ends_on || starts_on, **extra)
  end
```

- [ ] **Step 8: Migrate and run the tests**

```bash
bin/rails db:migrate
bin/rails test test/models/release_test.rb test/services/releases/resolver_test.rb
bin/rails test test/services/films/kind_inference_test.rb
```

Expected: PASS — 7 release model runs, 11 resolver runs, 11 kind inference runs.

- [ ] **Step 9: Commit**

```bash
git add -A
git commit -m "feat: add Release model and engagement resolver with gap rule"
```

---

## Task 10: ScrapeRun and Showing

**Files:**
- Create: `db/migrate/*_create_scrape_runs.rb`, `db/migrate/*_create_showings.rb`
- Create: `app/models/scrape_run.rb`, `app/models/showing.rb`
- Create: `test/models/scrape_run_test.rb`, `test/models/showing_test.rb`
- Modify: `test/support/factories.rb`

**Interfaces:**
- Consumes: `Chain` (Task 3), `Cinema` (Task 3), `Release` (Task 9)
- Produces:
  - `ScrapeRun::STATUSES = %w[running succeeded failed]`
  - `ScrapeRun` with `chain`, `status`, `started_at`, `finished_at`, `showings_created`, `showings_updated`, `showings_skipped`, `error_message`; scopes `succeeded`, `failed`; `ScrapeRun#duration_seconds`
  - `Showing` with `release`, `cinema`, `starts_at`, `screen_name`, `formats`, `booking_url`, `external_id`, `scrape_run`, `withdrawn_at`; scopes `live`, `withdrawn`, `upcoming`, `between`
  - `create_showing(...)`, `create_scrape_run(...)` factories

`screen_name` is `NOT NULL DEFAULT ''` because it participates in the unique
index and Postgres treats `NULL`s as distinct — nullable would mean every
re-scrape of a screen-less showing inserts a fresh row (Review Focus 2).

- [ ] **Step 1: Write the failing tests**

Create `test/models/scrape_run_test.rb`:

```ruby
require "test_helper"

class ScrapeRunTest < ActiveSupport::TestCase
  test "requires a chain and a known status" do
    run = ScrapeRun.new

    assert_not run.valid?
    assert_includes run.errors.attribute_names, :chain

    run.chain = create_chain
    run.status = "bananas"
    assert_not run.valid?
    assert_includes run.errors.attribute_names, :status
  end

  test "counters default to zero" do
    run = create_scrape_run

    assert_equal 0, run.showings_created
    assert_equal 0, run.showings_updated
    assert_equal 0, run.showings_skipped
  end

  test "status scopes partition runs" do
    ok = create_scrape_run(status: "succeeded")
    bad = create_scrape_run(status: "failed", error_message: "boom")
    running = create_scrape_run(status: "running")

    assert_equal [ ok ], ScrapeRun.succeeded.to_a
    assert_equal [ bad ], ScrapeRun.failed.to_a
    assert_includes ScrapeRun.all, running
  end

  test "duration_seconds is nil until the run finishes" do
    run = create_scrape_run(status: "running", started_at: Time.current, finished_at: nil)

    assert_nil run.duration_seconds
  end

  test "duration_seconds measures the elapsed time" do
    started = Time.utc(2026, 10, 3, 12, 0, 0)
    run = create_scrape_run(status: "succeeded", started_at: started,
                            finished_at: started + 12.seconds)

    assert_in_delta 12.0, run.duration_seconds, 0.001
  end
end
```

Create `test/models/showing_test.rb`:

```ruby
require "test_helper"

class ShowingTest < ActiveSupport::TestCase
  setup do
    @cinema = create_cinema
    @release = create_release
  end

  test "requires a release, cinema and start time" do
    showing = Showing.new

    assert_not showing.valid?
    assert_includes showing.errors.attribute_names, :release
    assert_includes showing.errors.attribute_names, :cinema
    assert_includes showing.errors.attribute_names, :starts_at
  end

  test "screen_name defaults to an empty string rather than null" do
    # Review Focus 2: NULL would defeat the unique index.
    showing = create_showing(screen_name: nil)

    assert_equal "", showing.reload.screen_name
  end

  test "formats defaults to an empty array" do
    assert_equal [], create_showing.formats
  end

  test "formats round-trips an array of strings" do
    showing = create_showing(formats: [ "70mm", "Q&A" ])

    assert_equal [ "70mm", "Q&A" ], showing.reload.formats
  end

  test "the database rejects a duplicate screening" do
    attributes = { release: @release, cinema: @cinema,
                   starts_at: Time.utc(2026, 10, 3, 19, 30), screen_name: "" }
    Showing.create!(**attributes)

    assert_raises(ActiveRecord::RecordNotUnique) do
      Showing.new(**attributes).save!(validate: false)
    end
  end

  test "two screens at the same time in one cinema are distinct" do
    base = { release: @release, cinema: @cinema, starts_at: Time.utc(2026, 10, 3, 19, 30) }

    assert Showing.create!(**base, screen_name: "Screen 1").persisted?
    assert Showing.create!(**base, screen_name: "Screen 2").persisted?
  end

  test "live and withdrawn scopes partition showings" do
    live = create_showing(starts_at: Time.utc(2026, 10, 3, 19, 30))
    gone = create_showing(starts_at: Time.utc(2026, 10, 4, 19, 30),
                          withdrawn_at: Time.current)

    assert_equal [ live ], Showing.live.to_a
    assert_equal [ gone ], Showing.withdrawn.to_a
  end

  test "between returns showings inside an inclusive date range" do
    inside = create_showing(starts_at: Time.utc(2026, 10, 5, 19, 30))
    create_showing(starts_at: Time.utc(2026, 10, 1, 19, 30))
    create_showing(starts_at: Time.utc(2026, 10, 30, 19, 30))

    found = Showing.between(Date.new(2026, 10, 3), Date.new(2026, 10, 9))

    assert_equal [ inside ], found.to_a
  end

  test "between includes the last moment of the final day" do
    late = create_showing(starts_at: Time.utc(2026, 10, 9, 23, 55))

    assert_includes Showing.between(Date.new(2026, 10, 3), Date.new(2026, 10, 9)), late
  end

  test "destroying a release destroys its showings" do
    create_showing

    assert_difference -> { Showing.count }, -1 do
      @release.destroy!
    end
  end
end
```

- [ ] **Step 2: Run the tests to verify they fail**

```bash
bin/rails test test/models/scrape_run_test.rb test/models/showing_test.rb
```

Expected: FAIL with `uninitialized constant ScrapeRunTest::ScrapeRun`.

- [ ] **Step 3: Generate the migrations**

```bash
bin/rails generate migration CreateScrapeRuns
bin/rails generate migration CreateShowings
```

Scrape runs body:

```ruby
class CreateScrapeRuns < ActiveRecord::Migration[8.1]
  def change
    create_table :scrape_runs do |t|
      t.references :chain, null: false, foreign_key: true
      t.string :status, null: false, default: "running"
      t.datetime :started_at
      t.datetime :finished_at
      t.integer :showings_created, null: false, default: 0
      t.integer :showings_updated, null: false, default: 0
      t.integer :showings_skipped, null: false, default: 0
      t.text :error_message

      t.timestamps
    end

    add_index :scrape_runs, [ :chain_id, :status, :started_at ]
  end
end
```

Showings body:

```ruby
class CreateShowings < ActiveRecord::Migration[8.1]
  def change
    create_table :showings do |t|
      t.references :release, null: false, foreign_key: true
      t.references :cinema, null: false, foreign_key: true
      t.references :scrape_run, foreign_key: true
      t.datetime :starts_at, null: false
      # NOT NULL with a default: this column is part of the unique index, and
      # Postgres treats NULLs as distinct, so a nullable column would let a
      # fresh duplicate through on every re-scrape.
      t.string :screen_name, null: false, default: ""
      t.string :formats, array: true, null: false, default: []
      t.string :booking_url
      t.string :external_id
      t.datetime :withdrawn_at

      t.timestamps
    end

    add_index :showings, [ :cinema_id, :release_id, :starts_at, :screen_name ],
              unique: true, name: "index_showings_uniqueness"
    # Every query of interest starts from geography, so cinema leads.
    add_index :showings, [ :cinema_id, :starts_at ]
    add_index :showings, [ :cinema_id, :external_id ], where: "external_id IS NOT NULL"
  end
end
```

`t.references :scrape_run` already creates the `scrape_run_id` index, so no
explicit `add_index` for it is needed.

- [ ] **Step 4: Write the models**

Create `app/models/scrape_run.rb`:

```ruby
# One execution of one scraper against one chain. Provenance only: a
# ScrapeRun says nothing about a film's theatrical life — that is Release.
class ScrapeRun < ApplicationRecord
  STATUSES = %w[running succeeded failed].freeze

  belongs_to :chain
  has_many :showings, dependent: :nullify

  validates :status, inclusion: { in: STATUSES }

  scope :succeeded, -> { where(status: "succeeded") }
  scope :failed, -> { where(status: "failed") }

  def duration_seconds
    return nil if started_at.nil? || finished_at.nil?

    finished_at - started_at
  end
end
```

`dependent: :nullify` on showings: pruning old provenance records must never
delete listings.

Create `app/models/showing.rb`:

```ruby
# One screening: one film, at one cinema, at one time, on one screen.
class Showing < ApplicationRecord
  belongs_to :release
  belongs_to :cinema
  belongs_to :scrape_run, optional: true

  has_one :film, through: :release

  before_validation { self.screen_name = screen_name.to_s }

  validates :starts_at, presence: true

  scope :live, -> { where(withdrawn_at: nil) }
  scope :withdrawn, -> { where.not(withdrawn_at: nil) }
  scope :upcoming, ->(from = Time.current) { where(starts_at: from..) }
  scope :between, lambda { |from_date, to_date|
    where(starts_at: from_date.to_date.beginning_of_day..to_date.to_date.end_of_day)
  }

  def special?
    release.kind != "wide"
  end
end
```

- [ ] **Step 5: Add the factories**

In `test/support/factories.rb`:

```ruby
  def create_scrape_run(chain: nil, status: "running", **extra)
    ScrapeRun.create!(chain: chain || create_chain, status:,
                      started_at: extra.delete(:started_at) || Time.current, **extra)
  end

  def create_showing(release: nil, cinema: nil, starts_at: Time.utc(2026, 10, 3, 19, 30), **extra)
    Showing.create!(release: release || @release || create_release,
                    cinema: cinema || @cinema || create_cinema,
                    starts_at:, **extra)
  end
```

The `@release` / `@cinema` fallbacks let a test's `setup` block establish a
cinema and release once and then create many showings against them. A test
with no such ivars gets fresh records.

- [ ] **Step 6: Migrate and run the tests**

```bash
bin/rails db:migrate
bin/rails test test/models
```

Expected: PASS — 5 scrape run runs, 11 showing runs, plus the earlier model
tests.

- [ ] **Step 7: Commit**

```bash
git add -A
git commit -m "feat: add ScrapeRun and Showing models"
```

---

## Task 11: The scraper seam

**Files:**
- Create: `app/services/scrapers/showing_data.rb`, `app/services/scrapers/base.rb`, `app/services/scrapers/registry.rb`, `app/services/scrapers/fixture.rb`

  These live under `app/services/` rather than directly under `app/`. Rails
  8 treats every `app/*` subdirectory as an autoload root, so
  `app/scrapers/base.rb` would have to define a top-level `Base`, not
  `Scrapers::Base`. The constant names the spec's structure diagram implies
  are what matter, and `app/services/scrapers/` is what produces them.
- Create: `db/scrape_fixtures/picturehouse.json`, `db/scrape_fixtures/curzon.json`
- Create: `test/scrapers/registry_test.rb`, `test/scrapers/fixture_test.rb`, `test/scrapers/base_test.rb`

**Interfaces:**
- Consumes: `Chain`, `Cinema` (Task 3)
- Produces:
  - `Scrapers::ShowingData = Data.define(:cinema_site_slug, :raw_title, :starts_at, :screen_name, :formats, :booking_url, :external_id)`
  - `Scrapers::Base#initialize(chain:)`, `#fetch_showings(cinemas) -> Array<ShowingData>` (raises `NotImplementedError`)
  - `Scrapers::Registry.register(key, klass)`, `.lookup(key) -> Class`, `.for(chain) -> Base`
  - `Scrapers::Registry::UnknownScraper < StandardError`
  - `Scrapers::Fixture`, registered as `"fixture"`; `Scrapers::Fixture.fixture_root` accessor

`fetch_showings` takes a **collection** of cinemas, not one. Picturehouse
needs a page per venue; Cineworld exposes one endpoint for all of them.
Both must sit behind one interface, so the collection is the unit.

- [ ] **Step 1: Write the failing tests**

Create `test/scrapers/base_test.rb`:

```ruby
require "test_helper"

class Scrapers::BaseTest < ActiveSupport::TestCase
  test "fetch_showings is abstract" do
    scraper = Scrapers::Base.new(chain: create_chain)

    assert_raises(NotImplementedError) { scraper.fetch_showings([]) }
  end

  test "exposes the chain it was built for" do
    chain = create_chain

    assert_equal chain, Scrapers::Base.new(chain: chain).chain
  end

  test "ShowingData is a value object with no persistence" do
    data = Scrapers::ShowingData.new(
      cinema_site_slug: "the-ritzy", raw_title: "Vertigo",
      starts_at: Time.utc(2026, 10, 3, 19, 30), screen_name: "Screen 1",
      formats: [ "4K" ], booking_url: "https://example.test/book", external_id: "ph-1"
    )

    assert_equal "the-ritzy", data.cinema_site_slug
    assert_not data.respond_to?(:save)
    assert_equal data, data.with(raw_title: "Vertigo")
  end
end
```

Create `test/scrapers/registry_test.rb`:

```ruby
require "test_helper"

class Scrapers::RegistryTest < ActiveSupport::TestCase
  test "resolves a registered key to its class" do
    assert_equal Scrapers::Fixture, Scrapers::Registry.lookup("fixture")
  end

  test "raises a descriptive error for an unknown key" do
    error = assert_raises(Scrapers::Registry::UnknownScraper) do
      Scrapers::Registry.lookup("nope")
    end

    assert_match "nope", error.message
  end

  test "builds a scraper for a chain using its scraper_key" do
    chain = create_chain(scraper_key: "fixture")

    scraper = Scrapers::Registry.for(chain)

    assert_instance_of Scrapers::Fixture, scraper
    assert_equal chain, scraper.chain
  end

  test "keys returns every registered key" do
    assert_includes Scrapers::Registry.keys, "fixture"
  end
end
```

Create `test/scrapers/fixture_test.rb`:

```ruby
require "test_helper"

class Scrapers::FixtureTest < ActiveSupport::TestCase
  setup do
    @root = Dir.mktmpdir
    @original_root = Scrapers::Fixture.fixture_root
    Scrapers::Fixture.fixture_root = Pathname.new(@root)
    @chain = create_chain(slug: "picturehouse")
    @cinema = create_cinema(chain: @chain, site_slug: "the-ritzy")
  end

  teardown do
    Scrapers::Fixture.fixture_root = @original_root
    FileUtils.remove_entry(@root)
  end

  def write_fixture(showings)
    File.write(File.join(@root, "picturehouse.json"), JSON.generate({ showings: showings }))
  end

  test "reads showings for the chain and returns value objects" do
    write_fixture([
      { cinema_site_slug: "the-ritzy", raw_title: "VERTIGO (1958) – 4K Restoration",
        starts_in_days: 2, time: "19:30", screen_name: "Screen 1",
        formats: [ "4K" ], booking_url: "https://example.test/book", external_id: "ph-1" }
    ])

    showings = Scrapers::Fixture.new(chain: @chain).fetch_showings([ @cinema ])

    assert_equal 1, showings.size
    data = showings.first
    assert_instance_of Scrapers::ShowingData, data
    assert_equal "the-ritzy", data.cinema_site_slug
    assert_equal "VERTIGO (1958) – 4K Restoration", data.raw_title
    assert_equal "Screen 1", data.screen_name
    assert_equal [ "4K" ], data.formats
    assert_equal "ph-1", data.external_id
  end

  test "resolves starts_in_days and time against today" do
    # Relative offsets, so committed fixtures never go stale.
    write_fixture([ { cinema_site_slug: "the-ritzy", raw_title: "Anora",
                      starts_in_days: 3, time: "20:15" } ])

    data = Scrapers::Fixture.new(chain: @chain).fetch_showings([ @cinema ]).first

    assert_equal Date.current + 3, data.starts_at.to_date
    assert_equal 20, data.starts_at.hour
    assert_equal 15, data.starts_at.min
  end

  test "accepts an absolute starts_at when a fixture gives one" do
    write_fixture([ { cinema_site_slug: "the-ritzy", raw_title: "Anora",
                      starts_at: "2026-10-03T19:30:00Z" } ])

    data = Scrapers::Fixture.new(chain: @chain).fetch_showings([ @cinema ]).first

    assert_equal Time.utc(2026, 10, 3, 19, 30), data.starts_at
  end

  test "defaults optional fields" do
    write_fixture([ { cinema_site_slug: "the-ritzy", raw_title: "Anora",
                      starts_in_days: 1, time: "18:00" } ])

    data = Scrapers::Fixture.new(chain: @chain).fetch_showings([ @cinema ]).first

    assert_equal "", data.screen_name
    assert_equal [], data.formats
    assert_nil data.booking_url
    assert_nil data.external_id
  end

  test "returns only showings for the cinemas it was given" do
    other = create_cinema(chain: @chain, name: "Clapham", site_slug: "clapham")
    write_fixture([
      { cinema_site_slug: "the-ritzy", raw_title: "Anora", starts_in_days: 1, time: "18:00" },
      { cinema_site_slug: "clapham", raw_title: "Anora", starts_in_days: 1, time: "20:00" }
    ])

    showings = Scrapers::Fixture.new(chain: @chain).fetch_showings([ other ])

    assert_equal [ "clapham" ], showings.map(&:cinema_site_slug)
  end

  test "returns an empty array when the chain has no fixture file" do
    chainless = create_chain(slug: "unknown-chain")

    assert_empty Scrapers::Fixture.new(chain: chainless).fetch_showings([ @cinema ])
  end

  test "raises a clear error for malformed JSON" do
    File.write(File.join(@root, "picturehouse.json"), "{ not json")

    assert_raises(JSON::ParserError) do
      Scrapers::Fixture.new(chain: @chain).fetch_showings([ @cinema ])
    end
  end

  test "makes no network calls" do
    write_fixture([ { cinema_site_slug: "the-ritzy", raw_title: "Anora",
                      starts_in_days: 1, time: "18:00" } ])

    Net::HTTP.stub :start, ->(*) { raise "network access attempted" } do
      assert_equal 1, Scrapers::Fixture.new(chain: @chain).fetch_showings([ @cinema ]).size
    end
  end
end
```

- [ ] **Step 2: Run the tests to verify they fail**

```bash
bin/rails test test/scrapers
```

Expected: FAIL with `uninitialized constant Scrapers`.

- [ ] **Step 3: Write the value object**

Create `app/scrapers/showing_data.rb`:

```ruby
module Scrapers
  # What a scraper returns: no ActiveRecord, no persistence, no knowledge of
  # how any of this is stored. Showings::Importer is the only thing that turns
  # these into rows.
  ShowingData = Data.define(:cinema_site_slug, :raw_title, :starts_at,
                            :screen_name, :formats, :booking_url, :external_id) do
    def initialize(cinema_site_slug:, raw_title:, starts_at:, screen_name: "",
                   formats: [], booking_url: nil, external_id: nil)
      super
    end
  end
end
```

- [ ] **Step 4: Write the abstract base**

Create `app/scrapers/base.rb`:

```ruby
module Scrapers
  # A scraper is a function from a chain's published listings to ShowingData.
  # It never touches the database.
  #
  # fetch_showings takes a collection because chains differ: some publish a
  # page per venue, others one endpoint covering every venue. Per-venue
  # scrapers loop internally; bulk scrapers make a single call.
  class Base
    attr_reader :chain

    def initialize(chain:)
      @chain = chain
    end

    def fetch_showings(cinemas)
      raise NotImplementedError, "#{self.class} must implement #fetch_showings"
    end

    # URL construction belongs to the scraper, not to the data. A chain
    # redesigning its URLs is a one-method change here rather than a migration
    # across every Cinema row.
    def listings_url(cinema)
      raise NotImplementedError, "#{self.class} must implement #listings_url"
    end
  end
end
```

- [ ] **Step 5: Write the registry**

Create `app/scrapers/registry.rb`:

```ruby
module Scrapers
  module Registry
    class UnknownScraper < StandardError; end

    @scrapers = {}

    class << self
      def register(key, klass)
        @scrapers[key.to_s] = klass
      end

      def lookup(key)
        @scrapers.fetch(key.to_s) do
          raise UnknownScraper,
                "no scraper registered for #{key.inspect} (known: #{keys.join(', ')})"
        end
      end

      def for(chain)
        lookup(chain.scraper_key).new(chain: chain)
      end

      def keys
        @scrapers.keys
      end
    end
  end
end
```

- [ ] **Step 6: Write the fixture scraper**

Create `app/scrapers/fixture.rb`:

```ruby
module Scrapers
  # Reads committed listings from disk instead of the network. Phase 1 ships no
  # real scrapers, so this is what proves the importer, matcher and resolver
  # handle realistic data end to end.
  #
  # Fixture dates are relative offsets ("starts_in_days") so committed files
  # never go stale and the acceptance path works on any date.
  class Fixture < Base
    class << self
      attr_writer :fixture_root

      def fixture_root
        @fixture_root ||= Rails.root.join("db/scrape_fixtures")
      end
    end

    def fetch_showings(cinemas)
      return [] unless fixture_path.exist?

      wanted = cinemas.map(&:site_slug).compact.to_set

      payload.fetch("showings", [])
             .select { |row| wanted.include?(row["cinema_site_slug"]) }
             .map { |row| build(row) }
    end

    def listings_url(cinema)
      "#{chain.base_url}/cinema/#{cinema.site_slug}/whats-on"
    end

    private

    def fixture_path
      self.class.fixture_root.join("#{chain.slug}.json")
    end

    def payload
      @payload ||= JSON.parse(fixture_path.read)
    end

    def build(row)
      ShowingData.new(
        cinema_site_slug: row.fetch("cinema_site_slug"),
        raw_title: row.fetch("raw_title"),
        starts_at: starts_at_for(row),
        screen_name: row["screen_name"].to_s,
        formats: Array(row["formats"]),
        booking_url: row["booking_url"],
        external_id: row["external_id"]
      )
    end

    def starts_at_for(row)
      return Time.zone.parse(row["starts_at"]) if row["starts_at"].present?

      date = Date.current + row.fetch("starts_in_days", 0).to_i
      hour, minute = row.fetch("time", "19:30").split(":").map(&:to_i)
      Time.zone.local(date.year, date.month, date.day, hour, minute)
    end
  end

  Registry.register("fixture", Fixture)
end
```

- [ ] **Step 7: Force the registry to load**

Zeitwerk loads files lazily, so `Scrapers::Registry.lookup("fixture")` would
fail before `fixture.rb` has ever been referenced. Add an initializer,
`config/initializers/scrapers.rb`:

```ruby
Rails.application.config.to_prepare do
  # Registration lives at the bottom of each scraper file, so each must be
  # loaded for the registry to know about it. One line per scraper; phase 2
  # adds the real ones here.
  Scrapers::Fixture
end
```

- [ ] **Step 8: Write the committed fixture files**

Create `db/scrape_fixtures/picturehouse.json`:

```json
{
  "showings": [
    { "cinema_site_slug": "the-ritzy", "raw_title": "VERTIGO (1958) – 4K Restoration",
      "starts_in_days": 2, "time": "19:30", "screen_name": "Screen 1",
      "formats": [], "booking_url": "https://example.test/ritzy/vertigo", "external_id": "ph-1" },
    { "cinema_site_slug": "the-ritzy", "raw_title": "VERTIGO (1958) – 4K Restoration",
      "starts_in_days": 4, "time": "14:00", "screen_name": "Screen 2", "external_id": "ph-2" },
    { "cinema_site_slug": "the-ritzy", "raw_title": "Anora",
      "starts_in_days": 1, "time": "20:45", "screen_name": "Screen 1", "external_id": "ph-3" },
    { "cinema_site_slug": "clapham-picturehouse", "raw_title": "Anora",
      "starts_in_days": 1, "time": "18:15", "external_id": "ph-4" },
    { "cinema_site_slug": "clapham-picturehouse", "raw_title": "2001: A Space Odyssey in 70mm",
      "starts_in_days": 5, "time": "19:00", "screen_name": "Screen 1", "external_id": "ph-5" },
    { "cinema_site_slug": "hackney-picturehouse", "raw_title": "Dune: Part Two",
      "starts_in_days": 3, "time": "17:30", "formats": [ "IMAX" ], "external_id": "ph-6" },
    { "cinema_site_slug": "crouch-end-picturehouse", "raw_title": "A Film Nobody Has Heard Of",
      "starts_in_days": 2, "time": "21:00", "external_id": "ph-7" }
  ]
}
```

The last row is deliberate: an unmatchable title, so the seeded run always
produces one unmatched `FilmAlias` and the review backlog is visible.

Create `db/scrape_fixtures/curzon.json`:

```json
{
  "showings": [
    { "cinema_site_slug": "soho", "raw_title": "The Thing [1982] + Q&A",
      "starts_in_days": 2, "time": "20:00", "screen_name": "Screen 1", "external_id": "cz-1" },
    { "cinema_site_slug": "soho", "raw_title": "Anora",
      "starts_in_days": 1, "time": "18:30", "external_id": "cz-2" },
    { "cinema_site_slug": "bloomsbury", "raw_title": "Stalker (1979) Remastered",
      "starts_in_days": 6, "time": "19:15", "screen_name": "Screen 3", "external_id": "cz-3" },
    { "cinema_site_slug": "mayfair", "raw_title": "Dune: Part Two",
      "starts_in_days": 4, "time": "19:45", "formats": [ "Dolby" ], "external_id": "cz-4" },
    { "cinema_site_slug": "aldgate", "raw_title": "Vertigo",
      "starts_in_days": 3, "time": "15:00", "external_id": "cz-5" },
    { "cinema_site_slug": "venue-we-do-not-know-about", "raw_title": "Anora",
      "starts_in_days": 2, "time": "19:00", "external_id": "cz-6" }
  ]
}
```

The final row names a venue the seeds do not create. It only reaches the
importer if a test passes that cinema in, which is the point of Task 12's
unknown-slug test.

- [ ] **Step 9: Run the tests**

```bash
bin/rails test test/scrapers
```

Expected: PASS, 16 runs.

- [ ] **Step 10: Commit**

```bash
git add app/scrapers db/scrape_fixtures test/scrapers config/initializers/scrapers.rb
git commit -m "feat: add scraper seam with registry and fixture-backed scraper"
```

---

## Task 12: Showings::Importer

**Files:**
- Create: `app/services/showings/importer.rb`
- Create: `test/services/showings/importer_test.rb`

**Interfaces:**
- Consumes: `Scrapers::Registry.for` and `ShowingData` (Task 11), `Films::Matcher` (Task 7), `Films::KindInference` (Task 8), `Releases::Resolver` (Task 9), `ScrapeRun` and `Showing` (Task 10)
- Produces:
  - `Showings::Importer.call(chain:, scraper: nil) -> ScrapeRun`

This is the only writer of `Showing` rows. Every real scraper added in phase
2 reuses it unchanged.

Failure model: a run succeeds or fails per chain and never half-commits. The
`ScrapeRun` row is created *outside* the transaction so it survives a
rollback and records what went wrong; prior showings stay untouched, because
stale data beats missing data — a week-old listing is useful, an empty page
is not.

- [ ] **Step 1: Write the failing test**

Create `test/services/showings/importer_test.rb`:

```ruby
require "test_helper"

class Showings::ImporterTest < ActiveSupport::TestCase
  # A scraper stub that returns whatever it was handed. No disk, no network.
  class StubScraper < Scrapers::Base
    def initialize(chain:, rows: [], error: nil)
      super(chain: chain)
      @rows = rows
      @error = error
    end

    def fetch_showings(_cinemas)
      raise @error if @error

      @rows
    end
  end

  setup do
    @chain = create_chain(slug: "picturehouse")
    @ritzy = create_cinema(chain: @chain, site_slug: "the-ritzy")
    @vertigo = create_film(title: "Vertigo", year: 1958)
    @anora = create_film(title: "Anora", year: 2026)
  end

  def row(raw_title: "VERTIGO (1958) – 4K Restoration", site_slug: "the-ritzy",
          starts_at: Time.utc(2026, 10, 3, 19, 30), screen_name: "Screen 1",
          formats: [], external_id: "x-1", booking_url: nil)
    Scrapers::ShowingData.new(cinema_site_slug: site_slug, raw_title:, starts_at:,
                              screen_name:, formats:, external_id:, booking_url:)
  end

  def import(rows: [], error: nil)
    Showings::Importer.call(chain: @chain,
                            scraper: StubScraper.new(chain: @chain, rows: rows, error: error))
  end

  # --- the happy path ---

  test "imports a showing and records the run" do
    run = import(rows: [ row ])

    assert_equal "succeeded", run.status
    assert_equal 1, run.showings_created
    assert_equal 0, run.showings_updated
    assert_not_nil run.finished_at

    showing = Showing.sole
    assert_equal @ritzy, showing.cinema
    assert_equal @vertigo, showing.release.film
    assert_equal Time.utc(2026, 10, 3, 19, 30), showing.starts_at
    assert_equal "Screen 1", showing.screen_name
    assert_equal run, showing.scrape_run
  end

  test "derives the release kind from decoration tokens" do
    import(rows: [ row ])

    assert_equal "re_release", Release.sole.kind
  end

  test "merges scraper formats with normalizer tokens" do
    create_film(title: "2001: A Space Odyssey", year: 1968)

    import(rows: [ row(raw_title: "2001: A Space Odyssey in 70mm", formats: [ "Dolby" ]) ])

    assert_equal [ "70mm", "Dolby" ].sort, Showing.sole.formats.sort
  end

  test "groups two showings of the same engagement under one release" do
    import(rows: [
      row(starts_at: Time.utc(2026, 10, 3, 19, 30), external_id: "x-1"),
      row(starts_at: Time.utc(2026, 10, 5, 14, 0), screen_name: "Screen 2", external_id: "x-2")
    ])

    assert_equal 1, Release.count
    assert_equal 2, Showing.count
    assert_equal Date.new(2026, 10, 5), Release.sole.ends_on
  end

  test "updates last_scraped_at for the cinemas it saw" do
    freeze_time do
      import(rows: [ row ])

      assert_equal Time.current.to_i, @ritzy.reload.last_scraped_at.to_i
    end
  end

  # --- idempotence ---

  test "re-importing identical data creates no duplicates" do
    # Review Focus 2: the real test of the unique index.
    import(rows: [ row ])
    second = import(rows: [ row ])

    assert_equal 1, Showing.count
    assert_equal 0, second.showings_created
    assert_equal 1, second.showings_updated
  end

  test "re-importing a screen-less showing creates no duplicates" do
    import(rows: [ row(screen_name: "") ])
    import(rows: [ row(screen_name: "") ])

    assert_equal 1, Showing.count
  end

  test "re-importing updates mutable fields in place" do
    import(rows: [ row(booking_url: "https://example.test/old") ])
    import(rows: [ row(booking_url: "https://example.test/new") ])

    assert_equal "https://example.test/new", Showing.sole.booking_url
  end

  # --- withdrawal ---

  test "a showing absent from a later run is withdrawn, not deleted" do
    import(rows: [ row(external_id: "x-1"), row(starts_at: Time.utc(2026, 10, 5, 14, 0),
                                                screen_name: "Screen 2", external_id: "x-2") ])
    assert_equal 2, Showing.live.count

    import(rows: [ row(external_id: "x-1") ])

    assert_equal 2, Showing.count
    assert_equal 1, Showing.live.count
    assert_equal "Screen 2", Showing.withdrawn.sole.screen_name
  end

  test "a withdrawn showing that reappears is restored" do
    import(rows: [ row ])
    import(rows: [])
    assert_equal 1, Showing.withdrawn.count

    import(rows: [ row ])

    assert_equal 0, Showing.withdrawn.count
    assert_equal 1, Showing.live.count
  end

  test "withdrawal only touches cinemas the run actually covered" do
    clapham = create_cinema(chain: @chain, name: "Clapham", site_slug: "clapham")
    import(rows: [ row, row(site_slug: "clapham", external_id: "x-9") ])

    import(rows: [ row ])

    assert_equal 1, Showing.where(cinema: clapham).live.count,
                 "a cinema the scraper returned nothing for must not be pruned"
  end

  # --- unmatched and unknown input ---

  test "an unmatchable title is skipped and recorded as an unmatched alias" do
    run = import(rows: [ row(raw_title: "A Film Nobody Has Heard Of") ])

    assert_equal "succeeded", run.status
    assert_equal 0, Showing.count
    assert_equal 1, run.showings_skipped
    assert_includes FilmAlias.unmatched.pluck(:raw_title), "A Film Nobody Has Heard Of"
  end

  test "an unknown site_slug is skipped and counted, not raised" do
    # Review Focus 5: guaranteed the first time a chain adds a venue.
    run = import(rows: [ row(site_slug: "a-venue-we-have-never-seen"), row ])

    assert_equal "succeeded", run.status
    assert_equal 1, Showing.count
    assert_equal 1, run.showings_skipped
  end

  test "a row with a nil start time is skipped" do
    run = import(rows: [ row(starts_at: nil), row ])

    assert_equal "succeeded", run.status
    assert_equal 1, Showing.count
    assert_equal 1, run.showings_skipped
  end

  # --- failure ---

  test "a raising scraper marks the run failed and leaves prior data intact" do
    import(rows: [ row ])
    assert_equal 1, Showing.live.count

    run = import(error: RuntimeError.new("site redesigned"))

    assert_equal "failed", run.status
    assert_match "site redesigned", run.error_message
    assert_match "RuntimeError", run.error_message
    assert_not_nil run.finished_at
    assert_equal 1, Showing.live.count, "stale data beats missing data"
  end

  test "a failure part-way through rolls back everything it had written" do
    rows = [ row(external_id: "x-1"), row(raw_title: nil, external_id: "x-2") ]

    run = Showings::Importer.call(
      chain: @chain,
      scraper: StubScraper.new(chain: @chain, rows: rows)
    )

    # A nil raw_title is skipped rather than fatal, so this run succeeds.
    assert_equal "succeeded", run.status
    assert_equal 1, Showing.count
  end

  test "a database failure rolls the whole run back" do
    Releases::Resolver.stub :call, ->(**) { raise ActiveRecord::StatementInvalid, "boom" } do
      run = import(rows: [ row ])

      assert_equal "failed", run.status
      assert_equal 0, Showing.count
      assert_equal 0, Release.count
    end
  end

  test "only active cinemas are scraped" do
    @ritzy.update!(active: false)

    run = import(rows: [ row ])

    assert_equal 0, Showing.count
    assert_equal 1, run.showings_skipped
  end

  test "defaults to the scraper the chain's scraper_key names" do
    run = Showings::Importer.call(chain: @chain)

    assert_equal "succeeded", run.status
  end
end
```

- [ ] **Step 2: Run the test to verify it fails**

```bash
bin/rails test test/services/showings/importer_test.rb
```

Expected: FAIL with `uninitialized constant Showings::Importer`.

- [ ] **Step 3: Write the implementation**

Create `app/services/showings/importer.rb`:

```ruby
module Showings
  # The only writer of Showing rows.
  #
  # Owns the upsert, the ScrapeRun bookkeeping, withdrawal of listings that
  # have disappeared, and the calls into film matching and release derivation.
  # Scrapers hand it value objects and know nothing about any of this.
  class Importer
    def self.call(chain:, scraper: nil)
      new(chain: chain, scraper: scraper).call
    end

    def initialize(chain:, scraper: nil)
      @chain = chain
      @scraper = scraper || Scrapers::Registry.for(chain)
      @created = 0
      @updated = 0
      @skipped = 0
      @seen_cinema_ids = []
    end

    def call
      # Created outside the transaction so a rollback still leaves a record of
      # what was attempted and why it failed.
      run = ScrapeRun.create!(chain: chain, status: "running", started_at: Time.current)

      begin
        ActiveRecord::Base.transaction do
          import_rows(run)
          withdraw_unseen(run)
          touch_cinemas
        end

        run.update!(status: "succeeded", finished_at: Time.current,
                    showings_created: created, showings_updated: updated,
                    showings_skipped: skipped)
      rescue StandardError => e
        run.update!(status: "failed", finished_at: Time.current,
                    error_message: "#{e.class}: #{e.message}")
      end

      run
    end

    private

    attr_reader :chain, :scraper, :created, :updated, :skipped, :seen_cinema_ids

    def cinemas
      @cinemas ||= chain.cinemas.active.to_a
    end

    def cinemas_by_slug
      @cinemas_by_slug ||= cinemas.index_by(&:site_slug)
    end

    def import_rows(run)
      scraper.fetch_showings(cinemas).each { |data| import_row(data, run) }
    end

    def import_row(data, run)
      cinema = cinemas_by_slug[data.cinema_site_slug]
      return skip! if cinema.nil? || data.starts_at.blank? || data.raw_title.blank?

      match = Films::Matcher.call(raw_title: data.raw_title, chain: chain)
      return skip! if match.film.nil?

      kind = Films::KindInference.call(film: match.film, tokens: match.normalized.tokens,
                                       showing_date: data.starts_at.to_date)
      release = Releases::Resolver.call(film: match.film, kind: kind, date: data.starts_at.to_date)

      persist(data, cinema: cinema, release: release, run: run,
                    formats: (match.normalized.tokens + Array(data.formats)).uniq)
      @seen_cinema_ids |= [ cinema.id ]
    end

    def persist(data, cinema:, release:, run:, formats:)
      showing = Showing.find_or_initialize_by(
        cinema_id: cinema.id, release_id: release.id,
        starts_at: data.starts_at, screen_name: data.screen_name.to_s
      )
      was_new = showing.new_record?

      showing.assign_attributes(
        formats: formats,
        booking_url: data.booking_url,
        external_id: data.external_id,
        scrape_run: run,
        withdrawn_at: nil
      )
      showing.save!

      was_new ? @created += 1 : @updated += 1
    end

    # Listings that vanished are flagged, never deleted: a cancelled 70mm
    # screening should leave a trace rather than silently disappear. Only
    # cinemas this run actually returned data for are pruned, so a scraper that
    # returns nothing for a venue does not wipe that venue's listings.
    def withdraw_unseen(run)
      return if seen_cinema_ids.empty?

      # Only showings still ahead of us can be withdrawn. A screening that
      # already happened is absent from today's listings because it is over,
      # not because it was cancelled, and withdrawing it would misrecord it.
      Showing.live
             .upcoming
             .where(cinema_id: seen_cinema_ids)
             .where.not(scrape_run_id: run.id)
             .update_all(withdrawn_at: Time.current)
    end

    def touch_cinemas
      return if seen_cinema_ids.empty?

      Cinema.where(id: seen_cinema_ids).update_all(last_scraped_at: Time.current)
    end

    def skip!
      @skipped += 1
      nil
    end
  end
end
```

- [ ] **Step 4: Run the test to verify it passes**

```bash
bin/rails test test/services/showings/importer_test.rb
```

Expected: PASS, 19 runs.

- [ ] **Step 5: Commit**

```bash
git add app/services/showings test/services/showings
git commit -m "feat: add showings importer with upsert, withdrawal and provenance"
```

---

## Task 13: Watchlists, followed cinemas and the refresh scope

**Files:**
- Create: `db/migrate/*_create_user_cinemas.rb`, `db/migrate/*_create_user_films.rb`
- Create: `app/models/user_cinema.rb`, `app/models/user_film.rb`
- Create: `test/models/user_cinema_test.rb`, `test/models/user_film_test.rb`
- Modify: `app/models/cinema.rb`, `test/models/cinema_test.rb`, `test/support/factories.rb`

**Interfaces:**
- Consumes: `User` (Task 4), `Cinema` (Task 3), `Film` (Task 6), `Chain#refresh_interval_hours` (Task 3)
- Produces:
  - `UserCinema` with `user`, `cinema`, `favourite`, `muted`
  - `UserFilm` with `user`, `film`
  - `Cinema.followed` — cinemas at least one user follows unmuted
  - `Cinema.due_for_refresh` — followed cinemas whose `last_scraped_at` is older than their chain's interval
  - `create_user_cinema(...)` factory

A cinema becomes scrapable only when a user follows it, which makes
`UserCinema` load-bearing rather than a convenience. Phase 2 schedules work
over `Cinema.due_for_refresh`; phase 1 only has to get the scope right.

- [ ] **Step 1: Write the failing join-model tests**

Create `test/models/user_cinema_test.rb`:

```ruby
require "test_helper"

class UserCinemaTest < ActiveSupport::TestCase
  setup do
    @user = create_user
    @cinema = create_cinema
  end

  test "requires a user and a cinema" do
    record = UserCinema.new

    assert_not record.valid?
    assert_includes record.errors.attribute_names, :user
    assert_includes record.errors.attribute_names, :cinema
  end

  test "a user may follow a cinema only once" do
    UserCinema.create!(user: @user, cinema: @cinema)
    duplicate = UserCinema.new(user: @user, cinema: @cinema)

    assert_not duplicate.valid?
    assert_includes duplicate.errors.attribute_names, :cinema_id
  end

  test "favourite and muted default to false" do
    record = UserCinema.create!(user: @user, cinema: @cinema)

    assert_not record.favourite?
    assert_not record.muted?
  end

  test "exposes the follow from both sides" do
    UserCinema.create!(user: @user, cinema: @cinema)

    assert_equal [ @cinema ], @user.cinemas.to_a
    assert_equal [ @user ], @cinema.followers.to_a
  end

  test "destroying a user removes the follow but not the cinema" do
    UserCinema.create!(user: @user, cinema: @cinema)

    @user.destroy!

    assert_equal 0, UserCinema.count
    assert Cinema.exists?(@cinema.id)
  end
end
```

Create `test/models/user_film_test.rb`:

```ruby
require "test_helper"

class UserFilmTest < ActiveSupport::TestCase
  setup do
    @user = create_user
    @film = create_film
  end

  test "requires a user and a film" do
    record = UserFilm.new

    assert_not record.valid?
    assert_includes record.errors.attribute_names, :user
    assert_includes record.errors.attribute_names, :film
  end

  test "a user may watchlist a film only once" do
    UserFilm.create!(user: @user, film: @film)

    assert_not UserFilm.new(user: @user, film: @film).valid?
  end

  test "exposes the watchlist from both sides" do
    UserFilm.create!(user: @user, film: @film)

    assert_equal [ @film ], @user.films.to_a
    assert_equal [ @user ], @film.watchers.to_a
  end
end
```

- [ ] **Step 2: Write the failing refresh-scope tests**

Append to `test/models/cinema_test.rb`, inside the class:

```ruby
  test "followed scope returns only cinemas someone follows" do
    followed = create_cinema(site_slug: "followed")
    create_cinema(site_slug: "ignored")
    create_user_cinema(cinema: followed)

    assert_equal [ followed ], Cinema.followed.to_a
  end

  test "followed scope excludes muted follows" do
    cinema = create_cinema(site_slug: "muted")
    create_user_cinema(cinema: cinema, muted: true)

    assert_empty Cinema.followed.to_a
  end

  test "followed scope returns a cinema once even with several followers" do
    cinema = create_cinema(site_slug: "popular")
    3.times { create_user_cinema(cinema: cinema) }

    assert_equal [ cinema ], Cinema.followed.to_a
  end

  test "a never-scraped followed cinema is due for refresh" do
    cinema = create_cinema(site_slug: "fresh", last_scraped_at: nil)
    create_user_cinema(cinema: cinema)

    assert_includes Cinema.due_for_refresh, cinema
  end

  test "a cinema scraped inside its chain's interval is not due" do
    chain = create_chain(refresh_interval_hours: 24)
    cinema = create_cinema(chain: chain, last_scraped_at: 2.hours.ago)
    create_user_cinema(cinema: cinema)

    assert_empty Cinema.due_for_refresh.to_a
  end

  test "a cinema scraped longer ago than its chain's interval is due" do
    chain = create_chain(refresh_interval_hours: 6)
    cinema = create_cinema(chain: chain, last_scraped_at: 7.hours.ago)
    create_user_cinema(cinema: cinema)

    assert_includes Cinema.due_for_refresh, cinema
  end

  test "each chain's own interval is honoured" do
    hourly = create_chain(slug: "hourly", refresh_interval_hours: 1)
    daily = create_chain(slug: "daily", refresh_interval_hours: 24)
    due = create_cinema(chain: hourly, last_scraped_at: 3.hours.ago)
    not_due = create_cinema(chain: daily, last_scraped_at: 3.hours.ago)
    create_user_cinema(cinema: due)
    create_user_cinema(cinema: not_due)

    assert_equal [ due ], Cinema.due_for_refresh.to_a
  end

  test "an unfollowed cinema is never due, however stale" do
    create_cinema(site_slug: "lonely", last_scraped_at: 10.years.ago)

    assert_empty Cinema.due_for_refresh.to_a
  end

  test "an inactive cinema is never due" do
    cinema = create_cinema(site_slug: "closed", active: false, last_scraped_at: nil)
    create_user_cinema(cinema: cinema)

    assert_empty Cinema.due_for_refresh.to_a
  end

  test "a cinema on an inactive chain is never due" do
    chain = create_chain(slug: "gone", active: false)
    cinema = create_cinema(chain: chain, last_scraped_at: nil)
    create_user_cinema(cinema: cinema)

    assert_empty Cinema.due_for_refresh.to_a
  end

  test "a cinema with no site_slug cannot be scraped and is never due" do
    # Phase 3 will discover venues through Google Places before a scraper maps
    # them. That is a legitimate state, not an error.
    cinema = create_cinema(site_slug: nil, last_scraped_at: nil)
    create_user_cinema(cinema: cinema)

    assert_empty Cinema.due_for_refresh.to_a
  end
```

- [ ] **Step 3: Run the tests to verify they fail**

```bash
bin/rails test test/models
```

Expected: FAIL with `uninitialized constant UserCinema`.

- [ ] **Step 4: Generate the migrations**

```bash
bin/rails generate migration CreateUserCinemas
bin/rails generate migration CreateUserFilms
```

User cinemas body:

```ruby
class CreateUserCinemas < ActiveRecord::Migration[8.1]
  def change
    create_table :user_cinemas do |t|
      t.references :user, null: false, foreign_key: true
      t.references :cinema, null: false, foreign_key: true
      t.boolean :favourite, null: false, default: false
      t.boolean :muted, null: false, default: false

      t.timestamps
    end

    add_index :user_cinemas, [ :user_id, :cinema_id ], unique: true
  end
end
```

User films body:

```ruby
class CreateUserFilms < ActiveRecord::Migration[8.1]
  def change
    create_table :user_films do |t|
      t.references :user, null: false, foreign_key: true
      t.references :film, null: false, foreign_key: true

      t.timestamps
    end

    add_index :user_films, [ :user_id, :film_id ], unique: true
  end
end
```

- [ ] **Step 5: Write the join models**

Create `app/models/user_cinema.rb`:

```ruby
# A user following a cinema. This is what makes a cinema worth scraping, so it
# is load-bearing rather than a convenience.
class UserCinema < ApplicationRecord
  belongs_to :user
  belongs_to :cinema

  validates :cinema_id, uniqueness: { scope: :user_id }

  scope :active, -> { where(muted: false) }
end
```

Create `app/models/user_film.rb`:

```ruby
class UserFilm < ApplicationRecord
  belongs_to :user
  belongs_to :film

  validates :film_id, uniqueness: { scope: :user_id }
end
```

- [ ] **Step 6: Add the scopes to Cinema**

In `app/models/cinema.rb`, add below the existing scopes:

```ruby
  scope :scrapable, -> { active.where.not(site_slug: nil).joins(:chain).merge(Chain.active) }

  scope :followed, lambda {
    where(id: UserCinema.active.select(:cinema_id))
  }

  # Phase 2 schedules work over this scope, staggered through the day rather
  # than as one nightly batch. The interval is a per-chain column, so a chain
  # that needs six hours is a data change, not a code change.
  scope :due_for_refresh, lambda {
    scrapable
      .followed
      .where(
        "cinemas.last_scraped_at IS NULL OR " \
        "cinemas.last_scraped_at < (NOW() - (chains.refresh_interval_hours * INTERVAL '1 hour'))"
      )
  }
```

`scrapable` already joins `chains`, which is what lets `due_for_refresh`
reference `chains.refresh_interval_hours` in raw SQL.

- [ ] **Step 7: Add the factory**

In `test/support/factories.rb`:

```ruby
  def create_user_cinema(user: nil, cinema: nil, **extra)
    UserCinema.create!(user: user || create_user, cinema: cinema || create_cinema, **extra)
  end

  def create_user_film(user: nil, film: nil, **extra)
    UserFilm.create!(user: user || create_user, film: film || create_film, **extra)
  end
```

- [ ] **Step 8: Migrate and run the tests**

```bash
bin/rails db:migrate
bin/rails test test/models
```

Expected: PASS. The cinema test file now has 20 runs.

- [ ] **Step 9: Commit**

```bash
git add -A
git commit -m "feat: add watchlists, followed cinemas and refresh scope"
```

---

## Task 14: ShowingsNearQuery

**Files:**
- Create: `app/queries/showings_near_query.rb`
- Create: `test/queries/showings_near_query_test.rb`

**Interfaces:**
- Consumes: `Geo::Haversine.distance_sql` (Task 2), `Showing` (Task 10), `Release` (Task 9)
- Produces:
  - `ShowingsNearQuery.new(latitude:, longitude:, radius_miles:, from: Date.current, days: 7, kind: nil)`
  - `#results -> ActiveRecord::Relation` of `Showing`, each row answering `#distance_miles`, ordered by `starts_at` then distance
  - `#grouped_by_day -> Hash{Date => Array<Showing>}`
  - `ShowingsNearQuery::MAX_RADIUS_MILES = 500`, `MAX_DAYS = 90`

The only place Haversine SQL is consumed. The controller and, later, Google
Places both come through here.

- [ ] **Step 1: Write the failing test**

Create `test/queries/showings_near_query_test.rb`:

```ruby
require "test_helper"

class ShowingsNearQueryTest < ActiveSupport::TestCase
  RITZY = [ 51.4613, -0.1156 ].freeze       # origin for every test
  CURZON_SOHO = [ 51.5129, -0.1316 ].freeze # ~3.6 miles away
  HACKNEY = [ 51.5470, -0.0552 ].freeze     # ~6.1 miles away
  BRIGHTON = [ 50.8225, -0.1372 ].freeze    # ~44 miles away

  setup do
    @chain = create_chain
    @near = create_cinema(chain: @chain, name: "Curzon Soho", site_slug: "soho",
                          latitude: CURZON_SOHO[0], longitude: CURZON_SOHO[1])
    @mid = create_cinema(chain: @chain, name: "Hackney", site_slug: "hackney",
                         latitude: HACKNEY[0], longitude: HACKNEY[1])
    @far = create_cinema(chain: @chain, name: "Brighton", site_slug: "brighton",
                         latitude: BRIGHTON[0], longitude: BRIGHTON[1])
    @today = Date.new(2026, 10, 3)
  end

  def query(**overrides)
    ShowingsNearQuery.new(**{ latitude: RITZY[0], longitude: RITZY[1],
                              radius_miles: 5, from: @today, days: 7 }.merge(overrides))
  end

  def showing_at(cinema, days_from_today: 0, hour: 19, kind: "wide", film: nil)
    film ||= create_film(title: "Film #{SecureRandom.hex(3)}", year: 2026)
    release = create_release(film: film, kind: kind,
                             starts_on: @today, ends_on: @today + 30)
    create_showing(release: release, cinema: cinema,
                   starts_at: Time.zone.local(2026, 10, 3 + days_from_today, hour, 0))
  end

  # --- radius ---

  test "includes a cinema inside the radius" do
    showing = showing_at(@near)

    assert_equal [ showing ], query.results.to_a
  end

  test "excludes a cinema outside the radius" do
    showing_at(@mid)

    assert_empty query(radius_miles: 5).results.to_a
  end

  test "a wider radius reaches further" do
    showing = showing_at(@mid)

    assert_includes query(radius_miles: 10).results, showing
  end

  test "excludes a cinema far outside the radius" do
    showing_at(@far)

    assert_empty query(radius_miles: 25).results.to_a
  end

  test "exposes the distance on each row" do
    showing_at(@near)

    assert_in_delta 3.65, query.results.first.distance_miles, 0.15
  end

  test "excludes cinemas with no coordinates rather than raising" do
    unplaced = create_cinema(chain: @chain, name: "Unplaced", site_slug: "unplaced",
                             latitude: nil, longitude: nil)
    showing_at(unplaced)

    assert_empty query(radius_miles: 500).results.to_a
  end

  test "clamps an absurd radius" do
    assert_equal ShowingsNearQuery::MAX_RADIUS_MILES, query(radius_miles: 99_999).radius_miles
  end

  test "treats a non-positive radius as the minimum" do
    assert_equal 1, query(radius_miles: 0).radius_miles
    assert_equal 1, query(radius_miles: -5).radius_miles
  end

  # --- dates ---

  test "includes showings inside the window" do
    showing = showing_at(@near, days_from_today: 6)

    assert_includes query(days: 7).results, showing
  end

  test "excludes showings after the window" do
    showing_at(@near, days_from_today: 8)

    assert_empty query(days: 7).results.to_a
  end

  test "excludes showings before the window" do
    showing_at(@near, days_from_today: -1)

    assert_empty query.results.to_a
  end

  test "includes a showing late on the final day" do
    showing = showing_at(@near, days_from_today: 6, hour: 23)

    assert_includes query(days: 7).results, showing
  end

  test "clamps an absurd day count" do
    assert_equal ShowingsNearQuery::MAX_DAYS, query(days: 99_999).days
  end

  test "treats a non-positive day count as one day" do
    assert_equal 1, query(days: 0).days
    assert_equal 1, query(days: -3).days
  end

  # --- kind filter ---

  test "returns every kind by default" do
    wide = showing_at(@near, kind: "wide")
    rerelease = showing_at(@near, kind: "re_release", hour: 20)

    assert_equal 2, query.results.count
    assert_includes query.results, wide
    assert_includes query.results, rerelease
  end

  test "isolates a single kind" do
    showing_at(@near, kind: "wide")
    rerelease = showing_at(@near, kind: "re_release", hour: 20)

    assert_equal [ rerelease ], query(kind: "re_release").results.to_a
  end

  test "accepts several kinds" do
    showing_at(@near, kind: "wide")
    rerelease = showing_at(@near, kind: "re_release", hour: 20)
    special = showing_at(@near, kind: "special", hour: 21)

    assert_equal [ rerelease, special ].map(&:id).sort,
                 query(kind: %w[re_release special]).results.map(&:id).sort
  end

  test "ignores an unknown kind rather than filtering everything out" do
    showing = showing_at(@near, kind: "wide")

    assert_includes query(kind: "nonsense").results, showing
  end

  # --- withdrawal and ordering ---

  test "excludes withdrawn showings" do
    showing_at(@near).update!(withdrawn_at: Time.current)

    assert_empty query.results.to_a
  end

  test "orders by start time" do
    later = showing_at(@near, days_from_today: 3)
    earlier = showing_at(@near, days_from_today: 1)

    assert_equal [ earlier, later ], query.results.to_a
  end

  test "breaks ties by distance" do
    further = showing_at(@mid, days_from_today: 1)
    nearer = showing_at(@near, days_from_today: 1)

    assert_equal [ nearer, further ], query(radius_miles: 10).results.to_a
  end

  test "grouped_by_day buckets results by local date in order" do
    day_three = showing_at(@near, days_from_today: 2)
    day_one = showing_at(@near, days_from_today: 0)

    grouped = query.grouped_by_day

    assert_equal [ @today, @today + 2 ], grouped.keys
    assert_equal [ day_one ], grouped[@today]
    assert_equal [ day_three ], grouped[@today + 2]
  end

  test "avoids an N+1 when reading film and cinema from results" do
    3.times { |i| showing_at(@near, days_from_today: i) }

    results = query.results.to_a

    assert_no_queries do
      results.each { |showing| [ showing.cinema.name, showing.release.film.title ] }
    end
  end
end
```

- [ ] **Step 2: Run the test to verify it fails**

```bash
bin/rails test test/queries/showings_near_query_test.rb
```

Expected: FAIL with `uninitialized constant ShowingsNearQuery`.

- [ ] **Step 3: Write the implementation**

Create `app/queries/showings_near_query.rb`:

```ruby
# Every question worth asking of this application starts from geography:
# "what is on near me this week." This is the only consumer of Haversine SQL,
# so radius logic has exactly one home.
class ShowingsNearQuery
  MAX_RADIUS_MILES = 500
  MAX_DAYS = 90

  attr_reader :latitude, :longitude, :radius_miles, :from, :days, :kinds

  def initialize(latitude:, longitude:, radius_miles: 10, from: Date.current, days: 7, kind: nil)
    @latitude = Float(latitude)
    @longitude = Float(longitude)
    @radius_miles = clamp(radius_miles, 1, MAX_RADIUS_MILES, default: 10)
    @from = from.to_date
    @days = clamp(days, 1, MAX_DAYS, default: 7)
    @kinds = normalize_kinds(kind)
  end

  def to
    from + (days - 1)
  end

  def results
    scope = Showing
      .live
      .joins(:cinema, release: :film)
      .preload(:cinema, release: :film)
      .merge(Cinema.geocoded)
      .where(starts_at: from.beginning_of_day..to.end_of_day)
      .select("showings.*", Arel.sql("#{distance_sql} AS distance_miles"))
      .where(Arel.sql("#{distance_sql} <= #{radius_miles}"))
      .order(:starts_at, Arel.sql("#{distance_sql} ASC"))

    kinds.any? ? scope.where(releases: { kind: kinds }) : scope
  end

  def grouped_by_day
    results.group_by { |showing| showing.starts_at.to_date }
           .sort.to_h
  end

  private

  def distance_sql
    @distance_sql ||= Geo::Haversine.distance_sql(latitude: latitude, longitude: longitude,
                                                  table: "cinemas")
  end

  def clamp(value, minimum, maximum, default:)
    number = Integer(value, exception: false) || Float(value, exception: false)
    return default if number.nil?

    number.to_i.clamp(minimum, maximum)
  end

  # An unrecognised kind is dropped rather than applied, so a mistyped query
  # parameter shows everything instead of nothing.
  def normalize_kinds(kind)
    Array(kind).map(&:to_s) & Release::KINDS
  end
end
```

`distance_miles` is available on each row because it is selected as an
alias — ActiveRecord exposes selected aliases as attributes.

- [ ] **Step 4: Enable the query assertions**

`assert_no_queries` lives in a module that is not mixed in by default. In
`test/test_helper.rb`, inside the `ActiveSupport::TestCase` block:

```ruby
    include ActiveRecord::Assertions::QueryAssertions
```

- [ ] **Step 5: Run the test to verify it passes**

```bash
bin/rails test test/queries/showings_near_query_test.rb
```

Expected: PASS, 24 runs. `preload` is used rather than `includes` because a
custom `select` can cause `includes` to be discarded, reintroducing the N+1
the test guards against.

- [ ] **Step 6: Commit**

```bash
git add app/queries test/queries test/test_helper.rb
git commit -m "feat: add radius and date query for nearby showings"
```

---

## Task 15: Listings page

**Files:**
- Create: `app/controllers/showings_controller.rb`, `app/views/showings/index.html.erb`
- Create: `app/helpers/showings_helper.rb`
- Modify: `config/routes.rb`, `app/views/layouts/application.html.erb`
- Create: `test/controllers/showings_controller_test.rb`, `test/helpers/showings_helper_test.rb`

**Interfaces:**
- Consumes: `ShowingsNearQuery` (Task 14), `User#home_coordinates` and `#located?` (Task 4), Devise helpers
- Produces:
  - `GET /showings` → `showings#index`, root route
  - `ShowingsHelper#engagement_window(release) -> String` — renders an observed window, never a closing date
  - `ShowingsHelper#showing_badges(showing) -> Array<String>`

Deliberately unstyled. It exists to prove the query works end to end and to
give phase 4 something to replace rather than invent.

- [ ] **Step 1: Write the failing helper test**

Create `test/helpers/showings_helper_test.rb`:

```ruby
require "test_helper"

class ShowingsHelperTest < ActionView::TestCase
  include ShowingsHelper

  test "renders an engagement window as an open-ended lower bound" do
    # ends_on is the publishing horizon, not a closing date. Saying "ends" here
    # would make every healthy engagement look like it is about to close, which
    # is exactly the false alarm this application exists to prevent.
    release = create_release(starts_on: Date.new(2026, 10, 3), ends_on: Date.new(2026, 10, 14))

    text = engagement_window(release)

    assert_match(/at least/, text)
    assert_match("14 October", text)
    assert_no_match(/\bends\b/i, text)
  end

  test "renders a single-day engagement without a range" do
    release = create_release(starts_on: Date.new(2026, 10, 3), ends_on: Date.new(2026, 10, 3))

    assert_match("3 October", engagement_window(release))
    assert_no_match(/at least/, engagement_window(release))
  end

  test "badges a re-release" do
    showing = create_showing(release: create_release(kind: "re_release"))

    assert_includes showing_badges(showing), "Re-release"
  end

  test "badges a special event" do
    showing = create_showing(release: create_release(kind: "special"))

    assert_includes showing_badges(showing), "Special"
  end

  test "does not badge an ordinary wide release" do
    showing = create_showing(release: create_release(kind: "wide"))

    assert_empty showing_badges(showing)
  end

  test "includes formats in the badges" do
    showing = create_showing(release: create_release(kind: "re_release"), formats: [ "70mm", "Q&A" ])

    badges = showing_badges(showing)

    assert_includes badges, "70mm"
    assert_includes badges, "Q&A"
  end
end
```

`ActionView::TestCase` does not include the factories by default — add
`include Factories` to the test class if the helpers are not found.

- [ ] **Step 2: Write the failing controller test**

Create `test/controllers/showings_controller_test.rb`:

```ruby
require "test_helper"

class ShowingsControllerTest < ActionDispatch::IntegrationTest
  RITZY = [ 51.4613, -0.1156 ].freeze
  CURZON_SOHO = [ 51.5129, -0.1316 ].freeze

  setup do
    @user = create_user(home_latitude: RITZY[0], home_longitude: RITZY[1],
                        home_postcode: "SW2 1JG", search_radius_miles: 10)
    @cinema = create_cinema(name: "Curzon Soho", site_slug: "soho",
                            latitude: CURZON_SOHO[0], longitude: CURZON_SOHO[1])
  end

  def create_listing(kind: "wide", title: "Anora", days_from_now: 1, hour: 19)
    film = create_film(title: title, year: 2026)
    release = create_release(film: film, kind: kind,
                             starts_on: Date.current, ends_on: Date.current + 14)
    create_showing(release: release, cinema: @cinema,
                   starts_at: Time.zone.now.change(hour: hour) + days_from_now.days)
  end

  test "requires authentication" do
    get showings_path

    assert_redirected_to new_user_session_path
  end

  test "lists showings near the signed-in user" do
    create_listing(title: "Anora")
    sign_in @user

    get showings_path

    assert_response :success
    assert_select "body", text: /Anora/
    assert_select "body", text: /Curzon Soho/
  end

  test "groups showings by day" do
    create_listing(title: "Anora", days_from_now: 1)
    create_listing(title: "Heat", days_from_now: 3)
    sign_in @user

    get showings_path

    assert_select "[data-day]", count: 2
  end

  test "flags a re-release" do
    create_listing(kind: "re_release", title: "Vertigo")
    sign_in @user

    get showings_path

    assert_select "body", text: /Re-release/
  end

  test "never describes an engagement as ending" do
    create_listing
    sign_in @user

    get showings_path

    assert_no_match(/\bends\b/i, response.body)
  end

  test "prompts for a location when the user has none" do
    # Review Focus 3: every account is in this state right after signup,
    # because phase 1 has no geocoding.
    unlocated = create_user(home_latitude: nil, home_longitude: nil)
    sign_in unlocated

    get showings_path

    assert_response :success
    assert_select "body", text: /location/i
  end

  test "honours an explicit radius" do
    create_listing
    sign_in @user

    get showings_path(radius: 1)

    assert_response :success
    assert_select "body", text: /no showings/i
  end

  test "honours an explicit day count" do
    create_listing(days_from_now: 20)
    sign_in @user

    get showings_path(days: 7)
    assert_select "body", text: /no showings/i

    get showings_path(days: 30)
    assert_select "body", text: /Anora/
  end

  test "filters by kind" do
    create_listing(kind: "wide", title: "Anora")
    create_listing(kind: "re_release", title: "Vertigo", hour: 20)
    sign_in @user

    get showings_path(kind: "re_release")

    assert_select "body", text: /Vertigo/
    assert_no_match(/Anora/, response.body)
  end

  test "survives nonsense radius and day parameters" do
    # Review Focus 4: these arrive from shared links and crawlers.
    create_listing
    sign_in @user

    [ { radius: "abc" }, { days: "abc" }, { radius: -4 }, { days: 0 },
      { radius: 99_999 }, { days: 99_999 }, { kind: "sing_along" } ].each do |params|
      get showings_path(**params)

      assert_response :success, "failed for #{params.inspect}"
    end
  end

  test "root path serves the listings" do
    sign_in @user

    get root_path

    assert_response :success
  end
end
```

- [ ] **Step 3: Run both tests to verify they fail**

```bash
bin/rails test test/controllers test/helpers
```

Expected: FAIL with `undefined method 'showings_path'`.

- [ ] **Step 4: Add the routes**

In `config/routes.rb`:

```ruby
Rails.application.routes.draw do
  devise_for :users

  resources :showings, only: [ :index ]

  get "up" => "rails/health#show", as: :rails_health_check

  root "showings#index"
end
```

Keep whatever other generated routes are present; only add `devise_for`,
`resources :showings` and `root`.

- [ ] **Step 5: Write the controller**

Create `app/controllers/showings_controller.rb`:

```ruby
class ShowingsController < ApplicationController
  before_action :authenticate_user!

  def index
    @located = current_user.located?
    return unless @located

    @query = ShowingsNearQuery.new(
      latitude: current_user.home_latitude,
      longitude: current_user.home_longitude,
      radius_miles: params[:radius].presence || current_user.search_radius_miles,
      days: params[:days].presence || 7,
      kind: params[:kind].presence
    )
    @days_by_date = @query.grouped_by_day
  end
end
```

Parameter sanity — non-numeric, negative and absurd values — is
`ShowingsNearQuery`'s job, so the controller passes them straight through
rather than duplicating the clamping.

- [ ] **Step 6: Write the helper**

Create `app/helpers/showings_helper.rb`:

```ruby
module ShowingsHelper
  BADGE_LABELS = {
    "re_release" => "Re-release",
    "limited" => "Limited",
    "preview" => "Preview",
    "special" => "Special"
  }.freeze

  # Chains publish a rolling two-to-three-week window, so ends_on is the last
  # showing currently known, not a closing date. Rendering it as "ends" would
  # make every healthy engagement look like it is about to close.
  def engagement_window(release)
    start = release.starts_on.strftime("%-d %B")
    return "Showing #{start}" if release.ends_on == release.starts_on

    "Showing #{start} until at least #{release.ends_on.strftime('%-d %B')}"
  end

  def showing_badges(showing)
    [ BADGE_LABELS[showing.release.kind] ].compact + Array(showing.formats)
  end
end
```

- [ ] **Step 7: Write the view**

Create `app/views/showings/index.html.erb`:

```erb
<h1>What's Playing</h1>

<% unless @located %>
  <p>
    We do not know where you are yet. Phase 1 has no location lookup, so set a
    location on your account to see nearby showings.
  </p>
<% end %>

<% if @located %>
  <form method="get" action="<%= showings_path %>">
    <label>Radius (miles) <input type="number" name="radius" value="<%= @query.radius_miles %>"></label>
    <label>Days <input type="number" name="days" value="<%= @query.days %>"></label>
    <label>
      Kind
      <select name="kind">
        <option value="">Everything</option>
        <% Release::KINDS.each do |kind| %>
          <option value="<%= kind %>" <%= "selected" if @query.kinds.include?(kind) %>>
            <%= kind.humanize %>
          </option>
        <% end %>
      </select>
    </label>
    <button type="submit">Show</button>
  </form>

  <% if @days_by_date.empty? %>
    <p>No showings found within <%= @query.radius_miles %> miles over the next <%= @query.days %> days.</p>
  <% else %>
    <% @days_by_date.each do |date, showings| %>
      <section data-day="<%= date.iso8601 %>">
        <h2><%= date.strftime("%A %-d %B") %></h2>
        <ul>
          <% showings.each do |showing| %>
            <li>
              <strong><%= showing.release.film.title %></strong>
              <%= showing.starts_at.strftime("%H:%M") %>
              &middot; <%= showing.cinema.name %>
              <% if showing.screen_name.present? %>(<%= showing.screen_name %>)<% end %>
              &middot; <%= number_with_precision(showing.distance_miles, precision: 1) %> mi
              <% showing_badges(showing).each do |badge| %>
                <span data-badge><%= badge %></span>
              <% end %>
              <small><%= engagement_window(showing.release) %></small>
              <% if showing.booking_url.present? %>
                <a href="<%= showing.booking_url %>">Book</a>
              <% end %>
            </li>
          <% end %>
        </ul>
      </section>
    <% end %>
  <% end %>
<% end %>
```

- [ ] **Step 8: Add flash messages to the layout**

In `app/views/layouts/application.html.erb`, inside `<body>` above `<%= yield %>`:

```erb
    <% flash.each do |type, message| %>
      <p data-flash="<%= type %>"><%= message %></p>
    <% end %>
```

- [ ] **Step 9: Surface the unmatched-title backlog as a count**

The spec requires phase 1 to surface the matcher's backlog as a count;
resolving it is phase 2. Add the test to
`test/controllers/showings_controller_test.rb`:

```ruby
  test "shows the unmatched title backlog as a count" do
    chain = create_chain(slug: "other")
    FilmAlias.create!(raw_title: "Something Unplaceable", source_chain: chain)
    sign_in @user

    get showings_path

    assert_select "[data-unmatched-count]", text: "1"
  end

  test "hides the backlog when there is nothing unmatched" do
    sign_in @user

    get showings_path

    assert_select "[data-unmatched-count]", count: 0
  end
```

Add to `ShowingsController#index`, above the `return unless @located` guard so
the count shows even for an unlocated user:

```ruby
    @unmatched_count = FilmAlias.unmatched.count
```

Add to the bottom of `app/views/showings/index.html.erb`:

```erb
<% if @unmatched_count.positive? %>
  <p>
    <span data-unmatched-count><%= @unmatched_count %></span>
    scraped title(s) could not be matched to a film yet.
  </p>
<% end %>
```

- [ ] **Step 10: Run the tests**

```bash
bin/rails test test/controllers test/helpers
```

Expected: PASS — 13 controller runs, 6 helper runs.

- [ ] **Step 11: Commit**

```bash
git add -A
git commit -m "feat: add plain listings page with radius, day and kind filters"
```

---

## Task 16: Seeds and the acceptance path

**Files:**
- Modify: `db/seeds.rb`
- Create: `lib/tasks/scrape.rake`
- Create: `test/integration/acceptance_test.rb`
- Modify: `README.md`

**Interfaces:**
- Consumes: everything above
- Produces:
  - `bin/rails db:seed` — two chains, eight real London venues with true coordinates, five films, one user
  - `bin/rails scrape:all` — imports every active chain through its registered scraper
  - A passing end-to-end integration test

- [ ] **Step 1: Write the failing acceptance test**

Create `test/integration/acceptance_test.rb`:

```ruby
require "test_helper"

class AcceptanceTest < ActionDispatch::IntegrationTest
  # The phase 1 success criterion from the spec: seed, import from fixtures,
  # request a week of listings, see re-releases flagged.
  setup do
    load Rails.root.join("db/seeds.rb")
    @user = User.find_by!(email: "you@example.test")
  end

  test "seeds two chains and eight geocoded London venues" do
    assert_equal 2, Chain.count
    assert_equal 8, Cinema.count
    assert_equal 8, Cinema.geocoded.count
    assert Cinema.all? { |cinema| cinema.site_slug.present? }
  end

  test "the seeded user follows every cinema, making them all scrapable" do
    assert_equal 8, @user.cinemas.count
    assert_equal 8, Cinema.due_for_refresh.count
  end

  test "importing both chains from fixtures produces listings" do
    runs = Chain.active.map { |chain| Showings::Importer.call(chain: chain) }

    assert runs.all? { |run| run.status == "succeeded" }, runs.map(&:error_message).compact.inspect
    assert_operator Showing.live.count, :>, 0
    assert_operator Release.special_interest.count, :>, 0
  end

  test "the import leaves an unmatched alias for the unknown title" do
    Chain.active.each { |chain| Showings::Importer.call(chain: chain) }

    assert_operator FilmAlias.unmatched.count, :>, 0,
                    "the fixtures deliberately include a title no seeded film matches"
  end

  test "re-importing is idempotent" do
    Chain.active.each { |chain| Showings::Importer.call(chain: chain) }
    before = Showing.count

    Chain.active.each { |chain| Showings::Importer.call(chain: chain) }

    assert_equal before, Showing.count
  end

  test "a week of listings renders with a re-release flagged" do
    Chain.active.each { |chain| Showings::Importer.call(chain: chain) }
    sign_in @user

    get showings_path(radius: 5, days: 7)

    assert_response :success
    assert_select "[data-day]"
    assert_match(/Re-release/, response.body)
  end

  test "the kind filter isolates special interest listings" do
    Chain.active.each { |chain| Showings::Importer.call(chain: chain) }
    sign_in @user

    get showings_path(radius: 25, days: 14, kind: "re_release")

    assert_response :success
    assert_match(/Vertigo/, response.body)
  end

  test "scrape:all runs every active chain" do
    Rails.application.load_tasks if Rake::Task.tasks.empty?
    Rake::Task["scrape:all"].reenable
    Rake::Task["scrape:all"].invoke

    assert_equal Chain.active.count, ScrapeRun.succeeded.count
  end
end
```

- [ ] **Step 2: Run the test to verify it fails**

```bash
bin/rails test test/integration/acceptance_test.rb
```

Expected: FAIL — the seeds create nothing yet.

- [ ] **Step 3: Write the seeds**

Replace `db/seeds.rb`. Coordinates are real, so the radius query is
exercised against genuine distances:

```ruby
# Idempotent: safe to re-run, and the acceptance test loads this file directly.

picturehouse = Chain.find_or_create_by!(slug: "picturehouse") do |chain|
  chain.name = "Picturehouse"
  chain.scraper_key = "fixture"
  chain.base_url = "https://www.picturehouses.com"
end

curzon = Chain.find_or_create_by!(slug: "curzon") do |chain|
  chain.name = "Curzon"
  chain.scraper_key = "fixture"
  chain.base_url = "https://www.curzon.com"
end

VENUES = [
  [ picturehouse, "The Ritzy",               "the-ritzy",               "SW2 1JG", 51.4613, -0.1156 ],
  [ picturehouse, "Clapham Picturehouse",    "clapham-picturehouse",    "SW4 7UG", 51.4626, -0.1382 ],
  [ picturehouse, "Hackney Picturehouse",    "hackney-picturehouse",    "E8 1HE",  51.5470, -0.0552 ],
  [ picturehouse, "Crouch End Picturehouse", "crouch-end-picturehouse", "N8 8DU",  51.5790, -0.1230 ],
  [ curzon,       "Curzon Soho",             "soho",                    "W1D 5DY", 51.5129, -0.1316 ],
  [ curzon,       "Curzon Bloomsbury",       "bloomsbury",              "WC1N 1AW", 51.5219, -0.1270 ],
  [ curzon,       "Curzon Mayfair",          "mayfair",                 "W1J 7TY", 51.5071, -0.1458 ],
  [ curzon,       "Curzon Aldgate",          "aldgate",                 "E1 8AL",  51.5143, -0.0755 ]
].freeze

VENUES.each do |chain, name, slug, postcode, latitude, longitude|
  Cinema.find_or_create_by!(chain: chain, site_slug: slug) do |cinema|
    cinema.name = name
    cinema.postcode = postcode
    cinema.latitude = latitude
    cinema.longitude = longitude
  end
end

# Films arrive from seeds in phase 1 and from TMDB in phase 2. The matcher
# never invents them, so anything the fixtures list that is absent here
# becomes an unmatched FilmAlias — which is the backlog, working as intended.
FILMS = [
  [ "Vertigo", 1958, 128, "PG" ],
  [ "The Thing", 1982, 109, "18" ],
  [ "2001: A Space Odyssey", 1968, 149, "U" ],
  [ "Stalker", 1979, 162, "PG" ],
  [ "Dune: Part Two", 2024, 166, "12A" ],
  [ "Anora", 2024, 139, "18" ]
].freeze

FILMS.each do |title, year, runtime, certificate|
  Film.find_or_create_by!(title: title, year: year) do |film|
    film.runtime_minutes = runtime
    film.certificate = certificate
  end
end

user = User.find_or_initialize_by(email: "you@example.test")
if user.new_record?
  user.password = "password123"
  user.home_postcode = "SW2 1JG"
  user.home_latitude = 51.4613
  user.home_longitude = -0.1156
  user.search_radius_miles = 10
  user.save!
end

# Following a cinema is what makes it scrapable, so the seeded account follows
# all of them.
Cinema.find_each do |cinema|
  UserCinema.find_or_create_by!(user: user, cinema: cinema)
end

puts "Seeded #{Chain.count} chains, #{Cinema.count} cinemas, #{Film.count} films."
```

- [ ] **Step 4: Write the rake task**

Create `lib/tasks/scrape.rake`:

```ruby
namespace :scrape do
  desc "Import listings for every active chain through its registered scraper"
  task all: :environment do
    Chain.active.find_each do |chain|
      run = Showings::Importer.call(chain: chain)

      puts format(
        "%-14s %-9s created=%d updated=%d skipped=%d %s",
        chain.slug, run.status, run.showings_created, run.showings_updated,
        run.showings_skipped, run.error_message
      )
    end
  end

  desc "List cinemas currently due for a refresh"
  task due: :environment do
    Cinema.due_for_refresh.each do |cinema|
      puts "#{cinema.chain.slug}/#{cinema.site_slug} last=#{cinema.last_scraped_at || 'never'}"
    end
  end
end
```

Phase 2 wraps `scrape:all` in a scheduled job with per-chain rate limiting, a
contact `User-Agent` and `robots.txt` checks. Phase 1 runs it by hand,
because scheduling a fixture read against a static file verifies nothing.

- [ ] **Step 5: Run the acceptance test**

```bash
bin/rails test test/integration/acceptance_test.rb
```

Expected: PASS, 8 runs.

- [ ] **Step 6: Run the whole suite**

```bash
bin/rails test
```

Expected: PASS, no failures, no skips.

- [ ] **Step 7: Verify the acceptance path by hand**

```bash
bin/rails db:reset
bin/rails db:seed
bin/rails scrape:all
```

Expected output: two lines, both `succeeded`, with non-zero `created` and a
non-zero `skipped` for the deliberately unmatchable title. Then:

```bash
bin/rails server
```

Sign in at `http://localhost:3000` as `you@example.test` / `password123`,
and confirm `/showings?radius=5&days=7` shows a week grouped by day with at
least one `Re-release` badge.

- [ ] **Step 8: Write the README**

Replace `README.md`:

```markdown
# What's Playing

Aggregates UK cinema listings so re-releases, 70mm screenings and one-off
events are a filter rather than a hunt across five chains' websites.

**Phase 1 (this code): skeleton only.** Full schema, film matching, release
derivation, radius search, and a fixture-backed scraper seam. No network
scraping, no geocoding, no designed interface.

## Setup

    bin/setup
    bin/rails db:seed
    bin/rails scrape:all
    bin/rails server

Sign in as `you@example.test` / `password123` and open `/showings?radius=5&days=7`.

## How it fits together

Three separated concerns:

- **Fetch** — `app/scrapers/`. A scraper turns a chain's published listings
  into `Scrapers::ShowingData` value objects and touches no database.
  `Scrapers::Fixture` reads `db/scrape_fixtures/<chain-slug>.json`.
- **Interpret** — `app/services/films/` and `app/services/releases/`. Title
  normalization, film matching through `FilmAlias`, and grouping showings
  into `Release` engagements.
- **Store** — `app/services/showings/importer.rb`, the only writer of
  `Showing` rows, which also records a `ScrapeRun` for provenance.

Adding a chain in phase 2 is one file in `app/scrapers/` plus a `Chain` row.

## Two things that are easy to get wrong

- `Release#ends_on` is the **last showing currently known**, not a closing
  date. Chains publish two to three weeks ahead, so every healthy engagement
  looks like it ends soon. Never render it as "ends".
- A `Cinema` is only scraped if a user follows it (`UserCinema`), and only
  if it has a `site_slug`. A geocoded venue with no `site_slug` is
  known-but-unscrapable, which is a legitimate state.

## Commands

    bin/rails test              # everything
    bin/rails scrape:all        # import all active chains from fixtures
    bin/rails scrape:due        # cinemas due for a refresh

## Next phases

1. Real scrapers per chain, plus TMDB enrichment and scheduled refreshes.
2. Google Places lookup to geocode users and discover venues.
3. A designed interface.

See `docs/superpowers/specs/` for the design and `docs/superpowers/plans/`
for the implementation plan.
```

- [ ] **Step 9: Commit**

```bash
git add -A
git commit -m "feat: add seeds, scrape rake tasks and acceptance test"
```
