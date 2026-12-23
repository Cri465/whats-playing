# What's Playing

UK cinema chains only publish listings on their own sites, so finding
re-releases, 70mm screenings, Q&As and short runs means checking each chain
every week. What's Playing gathers listings for the cinemas near you and shows
them by day, with the special screenings badged and filterable.

The sample chains run on listings read from files in `db/scrape_fixtures/`.
ODEON, Vue, Cineworld, Everyman and Showcase are real chains read through gems
(see "Chains" below). Jobs run in Solid Queue
(start the worker with `bin/jobs`), but there is no geocoding yet. Your location
and the cinemas you follow are set through seeds or the console, not a screen.

Ruby 4.0.10, Rails 8.1, PostgreSQL, Devise.

## Setup

PostgreSQL must be running and reachable over the local socket as your own
user, with the `pg_trgm` extension available (it ships with the standard
contrib package). Then:

```sh
bin/setup --skip-server   # bundle install, then db:prepare (creates and loads the schema)
bin/rails db:seed         # 7 chains, 13 cinemas, 6 films, and two dev users
bin/rails scrape:all      # imports the sample listings (and the real chains, see below)
bin/dev                   # starts the server on http://localhost:3000
bin/jobs                  # in a second terminal: runs background jobs
```

Plain `bin/setup` does the same as the first line and then starts the server.
An existing checkout runs `bin/rails db:prepare` once (not just `db:migrate`)
to create the development queue database.

The demo login is `you@example.test` / `password123`. It lives at The Ritzy
(Brixton) with a 10 mile radius and follows all eight cinemas. After signing in
open `/showings?radius=5&days=7`: a week of listings grouped by day, with
Vertigo badged as a re-release. The demo user is never created when
`Rails.env` is production.

The seeds can be run again at any time without duplicating anything.
`scrape:all` can too: showings are found by cinema, release, time and screen.

## Commands

Rake tasks with brackets are quoted because zsh treats unquoted `[...]` as a glob and fails with "no matches found".

```sh
bin/rails test              # the test suite
bin/rubocop                 # style
bin/ci                      # setup, style, audits, Brakeman, tests and seeds
bin/rails scrape:all        # import every active chain, one line each
bin/rails 'scrape:all[vue]'   # import just the chains named (comma-separated slugs)
bin/rails scrape:due        # import the cinemas due for a refresh, one line per chain
bin/rails 'scrape:due[vue,odeon]'  # the same, for just those chains
bin/rails cinemas:sync      # refresh every gem chain's cinemas (needs the network)
bin/rails 'cinemas:sync[vue]' # refresh just the chains named
bin/rails refresh:report    # when each gem chain's new showings appeared (see "Refreshes")
bin/rails films:verify_all  # queue a TMDB lookup for every unverified film (needs bin/jobs)
```

`scrape:all` prints the chain, its status, the counts created, updated and
skipped, and the error if it failed. Showings that haven't changed are left
alone and not counted. A chain that fails does not stop the next.
Imports fetch only active cinemas that a user follows and hasn't muted, over a
14-day window (today to today + 13, London dates).
`scrape:due` imports just the cinemas that are followed and unmuted, active,
have a `site_slug`, and were never scraped or last scraped longer ago than their
chain's `refresh_interval_hours`; it prints the same line per chain and skips
chains with nothing due.

Both take an optional comma-separated list of chain slugs (any `Chain`, the
sample ones too) and import only those active chains; an unknown slug aborts
before anything is imported. Quote the brackets, as in the commands above.

Skipped rows are the ones that can't be used, mostly a title that matches no
film. Unmatched titles are kept as `FilmAlias` rows with no film, and the page
shows how many there are. A row for a venue with no cinema row, like
`unknown-venue` in the samples, is never asked for, so it isn't counted at all.

## Structure

- `app/services/scrapers/`: fetch. A scraper turns a chain's listings into
  `ShowingData` and never touches the database. It must raise on failure, never
  return an empty list to mean "failed", because empty means "nothing is on".
  `Registry` maps `Chain#scraper_key` to a class; `Fixture` reads the sample
  files; `CinebaseChain` translates the chain gems' performances.
- `app/services/chain_gems.rb`, `chain_gem.rb`: the settings of each chain read
  through a gem (slug, name, film id scheme, token, how a cinema is named).
  `Scrapers::CinebaseChain` is the scraper registered for all five.
- `app/services/cinemas/sync.rb`: `Cinemas::Sync` mirrors one chain's cinema
  list into that chain's cinemas (run by `cinemas:sync`).
- `app/services/films/`: interpret. `TitleNormalizer` cleans a raw title,
  `Matcher` finds the film for it, and `KindInference` decides whether a
  showing is a re-release, preview, special and so on.
- `app/jobs/films/`: `VerifyJob` looks a film up on TMDB; `RetryUnverifiedJob`
  queues it again daily for films still unverified.
- `app/jobs/showings/`: `RefreshCinemaJob` imports one cinema (locked per
  cinema, skipped if scraped or attempted within its chain's window unless forced);
  `RefreshChainJob` queues a forced cinema job per followed cinema of a chain.
- `app/services/showings/queue_refresh.rb`: queues cinema refreshes on a named
  queue. `publish_report.rb` counts when a chain's new showings appeared.
- `app/controllers/concerns/refreshes_followed_cinemas.rb`: the refresh on a
  visit.
- `config/queue.yml`, `config/recurring.yml`: the workers and the schedule.
- `app/services/releases/resolver.rb`: finds or makes the release (one spell of
  a film in cinemas) a showing belongs to.
- `app/services/showings/importer.rb`: store. The only code that writes
  showings. Each run is recorded as a `ScrapeRun`, and a failed run rolls back
  its changes so good listings aren't lost.
- `app/queries/showings_near_query.rb`: the search by distance, radius, days and
  kind. The only place the distance SQL lives.
- `app/controllers/showings_controller.rb` and `app/views/showings/`: the page.
- `app/controllers/admin/`: the admin pages, so far the list of films awaiting
  a choice between TMDB candidates.
- `db/scrape_fixtures/<chain-slug>.json`: the sample listings.
- `lib/tasks/scrape.rake`, `lib/tasks/cinemas.rake`, `lib/tasks/films.rake`, `lib/tasks/refresh.rake`: the tasks above.

### Sample listings

Each file is `{ "showings": [ ... ] }`. A row has `cinema_site_slug`,
`raw_title`, and either `starts_in_days` plus `time` (`"19:30"`, a day offset
from today so the files never go stale) or an absolute `starts_at`. It may also
have `screen_name`, `formats`, `booking_url` and `external_id`. The files
include a decorated re-release title, a Q&A, 70mm, IMAX, a venue no cinema row
has, and a film nobody has heard of, to show the matching and skipping.

## Adding a chain

A chain with a cinebase gem:

1. Add an entry to `ChainGems` in `app/services/chain_gems.rb` (slug, name,
   `base_url`, the gem's namespace, `film_scheme`, token step and cinema name).
2. Add its gem to the Gemfile.
3. If it has a new film id scheme, add it to `FilmIdentifier::SCHEMES`.
4. Run `bin/rails 'cinemas:sync[<slug>]'` to create the `Chain` row and its
   cinemas. Registration is automatic: `config/initializers/scrapers.rb`
   registers `Scrapers::CinebaseChain` for every `ChainGems` entry.
5. Have someone follow the cinemas (`UserCinema`). Imports fetch only
   followed, unmuted cinemas, so an unfollowed cinema is never scraped.

A chain without a gem:

1. Write a scraper class under `app/services/scrapers/` that inherits `Base`,
   implements `fetch_showings(cinemas, from:, to:)` (`from` and `to` are London
   dates, both included; return `ShowingData`, raise on failure), and
   optionally `listings_url(cinema)`.
2. Register it in `config/initializers/scrapers.rb`, for example
   `Scrapers::Registry.register("example", Scrapers::Example)`.
3. Create the `Chain` row with that `scraper_key`, its `base_url`, and its
   cinemas with their `site_slug` (the chain's own ID for the venue),
   coordinates and postcode. A cinema with no `site_slug` is known but not
   scrapable.
4. Have someone follow the cinemas (`UserCinema`), as above.

The sample chains use the `fixture` key; each gem chain uses its own slug
(`odeon`, `vue`, `cineworld`, `everyman`, `showcase`).

## Chains

ODEON, Vue, Cineworld, Everyman and Showcase come from gems: `odeon_uk`, `vue_uk`,
`cineworld_uk`, `everyman_uk`, `showcase_uk`, plus the shared `cinebase`. They are
private forks of Andy Croll's gems under `github.com/Cri465`, so `bundle install`
needs read access to those repos. ODEON's and Cineworld's gems fetch their tokens
through curl-impersonate, which isn't in the repos: put it in the gem checkout's
`vendor/curl-impersonate/bin/` or on the `PATH`. The other three need nothing extra.

To work on a gem, point Bundler at a checkout of its `main` branch (saved in
`.bundle/config`, which isn't committed):

```sh
bundle config set --local local.odeon_uk ~/projects/gems/odeon_uk
```

The app then runs the checkout's code. `Gemfile.lock` records its latest commit, so
push the gem before pushing the app.

Sync the cinemas (needs the network) with:

```sh
bin/rails cinemas:sync                # all five chains, one line each
bin/rails 'cinemas:sync[vue]'           # one chain
bin/rails 'cinemas:sync[vue,cineworld]' # several
```

A chain that fails is reported and the rest carry on; cinemas a chain no longer
lists are deactivated, never deleted.

The seeds add the five chains and one cinema each near Hull, so seeding needs
no network: ODEON Hull (`440`), Vue Hull (`10065`), Cineworld Hull (`40`),
Everyman York (`X06TJ`) and Showcase Leeds (`X06JK`). Outside production they
also create `hull@example.test` / `password123`, based at ODEON Hull with a 10
mile radius and following all five. York and Leeds are outside that radius, so
open `/showings?radius=60` to see all five cinemas. The demo user doesn't follow
them.

`scrape:all` and `scrape:due` import these chains for real through the gems, so
they need the network and, for ODEON and Cineworld,
curl-impersonate.

## Refreshes

Listings refresh in the background, so `bin/jobs` must run beside the server
(`bin/dev` in one terminal, `bin/jobs` in another); jobs queued while it isn't
running wait in the queue database.

Queues are named for how soon their jobs should run:

- `within_5_seconds`: refreshing the cinemas a user has just followed or is
  visiting. It has its own worker, polling every second.
- `within_5_minutes`: `Films::VerifyJob` (TMDB lookups) and the visit refreshes
  beyond the cap below.
- `within_1_hour`: the scheduled chain refreshes (`Showings::RefreshChainJob`
  and the cinema jobs it queues).
- `within_1_day`: `Films::RetryUnverifiedJob` and Solid Queue's own cleanup.

The last three share one worker polling every 10 seconds, fastest queue first.

**Schedule.** For the first four weeks `config/recurring.yml` queues
`refresh_<slug>` for ODEON, Vue, Cineworld, Everyman and Showcase every 3 hours
(`0 */3 * * *`, London time), in development and production. That shows when
each chain's new showings appear. Then run `bin/rails refresh:report` and pick
each chain's times from it, replacing the 3-hourly entries.

A chain refresh queues one forced `Showings::RefreshCinemaJob` per cinema with
followers. Each cinema is locked while it refreshes, so a job that finds it
busy waits, blocked, and is released when the lock frees. Different cinemas are
fetched side by side, but save one at a time, because they share titles, films
and releases.

A failed refresh is logged. One that looks temporary (a dropped connection, a
timeout, HTTP 429 or 5xx) is tried up to three times in all.

**Triggers.**

- Following a cinema queues it on `within_5_seconds` (not if muted).
- A user's first page load after 30 minutes away queues their stale followed
  cinemas: up to 10 on `within_5_seconds`, the rest on `within_5_minutes`.
- Either way, a cinema scraped or attempted within its chain's
  `refresh_window_minutes` (default 60) is skipped; the scheduled chain refresh forces it.
- Seeded follows queue refreshes like any other, so a fresh development
  database fills its listings once `bin/jobs` runs. Re-seeding creates no new
  follows, so it queues nothing.

`scrape:all` and `scrape:due` (see Commands) still import by hand, and use
`chains.refresh_interval_hours`.

**Publish report.** `bin/rails refresh:report` prints, per gem chain, a grid of
weekdays by 3-hour London slots (over the last 28 days): how many new showings
first appeared in each. A `0` means the slot was fetched and nothing new appeared; `-` means
it was never fetched. Each cinema's first import is left out, as it brings
in everything at once (`cinemas.first_scraped_at`).

## Premium screens

`showings.premium_screen` is true on a chain's premium screens: IMAX, iSense,
Dolby and XL (ODEON), EPIC (Vue), Superscreen (Cineworld) and XPlus (Showcase).
Each chain's gem decides, through cinebase's `premium_screen?`. 4DX, ScreenX and
Infinity Vision don't count, and Everyman labels none.

```ruby
cinema.next_showing(film)               # one cinema's next on any screen, or nil; film is optional
cinema.next_premium_showing(film)       # the same, premium screens only
film.next_showings                      # each cinema's next on any screen, soonest first
film.next_premium_showings              # the same, premium screens only
film.next_premium_showings(cinemas: user.followed_cinemas)
Showing.premium.of_film(film).next_per_cinema   # the scopes underneath
ShowingsNearQuery.new(latitude:, longitude:, film:, premium: true).results
```

They only know what has been imported: followed cinemas, up to 14 days ahead.

## TMDB

Films are checked against TMDB. Put a read access token in the credentials
(`bin/rails credentials:edit`):

```yaml
tmdb:
  read_access_token: <your token>
```

Without a token, lookups are skipped and the films stay unverified.

Creating a film without a `tmdb_id` queues `Films::VerifyJob`. It searches TMDB
and either verifies the film (sets its `tmdb_id` and fills in title, year,
runtime, certificate and synopsis, merging into any film that already holds that
id), stores up to three possible matches as `FilmCandidate` rows when it can't
tell, or leaves the film unverified when nothing looks like it. TMDB errors are
retried. Jobs only run while `bin/jobs` does; jobs queued while it isn't running
wait in the queue database.

Admins (`users.admin`; the seeded demo user is one) can settle borderline
matches at `/admin/film_reviews`: pick the right TMDB film for each unverified
film, or "None of these" to leave it unverified. Everyone else gets a 404.

Every day at 4am `Films::RetryUnverifiedJob` queues a lookup again for each
unverified film that hasn't been checked in the last 24 hours and isn't waiting
on a choice between candidates (it does nothing without a token).

## "Until at least"

A release's `ends_on` is the last showing we know about so far, not an end date:
chains publish only a week or two ahead, and a film can be held over. The page
therefore never says a film "ends". It says "Showing 21 December until at least
23 December", or just "Showing 21 December" for a one-day release.

When a run no longer sees a showing at a cinema it covered, the showing is
withdrawn, and the release's dates shrink to the showings that are still live.
