# What's Playing

UK cinema chains only publish listings on their own sites, so finding
re-releases, 70mm screenings, Q&As and short runs means checking each chain
every week. What's Playing gathers listings for the cinemas you follow and shows
the films as a wall of posters, one day at a time or all together, with the
special screenings badged among each film's times.

ODEON, Vue, Cineworld, Everyman and Showcase are read through gems (see
"Chains" below). Jobs run in Solid Queue
(start the worker with `bin/jobs`).

Ruby 4.0.10, Rails 8.1, PostgreSQL, Devise.

## Setup

PostgreSQL must be running and reachable over the local socket as your own
user, with the `pg_trgm` extension available (it ships with the standard
contrib package). Then:

```sh
bin/setup --skip-server   # bundle install, then db:prepare (creates and loads the schema)
bin/rails db:seed         # 5 chains, 5 cinemas near Hull, a few places and a dev user
bin/rails cinemas:sync    # every cinema of the five chains (needs the network)
bin/rails places:import   # every UK place to search for (needs the network)
bin/rails scrape:all      # imports the followed cinemas (needs the network, see "Chains")
bin/dev                   # starts the server on http://localhost:3000
bin/jobs                  # in a second terminal: runs background jobs
```

Plain `bin/setup` does the same as the first line and then starts the server.
An existing checkout runs `bin/rails db:prepare` once (not just `db:migrate`)
to create the development queue database.

The demo login is `you@example.test` / `password123`. It follows five cinemas
in and around Hull, so after an import `/` shows the films on at them today.
The demo user is never created when `Rails.env` is
production.

The seeds can be run again at any time without duplicating anything.
`scrape:all` can too: showings are found by cinema, release, time and screen.

## Commands

Rake tasks with brackets are quoted because zsh treats unquoted `[...]` as a glob and fails with "no matches found".

```sh
bin/rails test              # the test suite, without the browser tests
bin/rails test:system       # the browser tests (see "Browser tests")
bin/rubocop                 # style
bin/ci                      # setup, style, audits, Brakeman, seeds and all the tests
bin/rails scrape:all        # import every active chain, one line each
bin/rails 'scrape:all[vue]'   # import just the chains named (comma-separated slugs)
bin/rails scrape:due        # import the cinemas due for a refresh, one line per chain
bin/rails 'scrape:due[vue,odeon]'  # the same, for just those chains
bin/rails cinemas:sync      # refresh every gem chain's cinemas (needs the network)
bin/rails 'cinemas:sync[vue]' # refresh just the chains named
bin/rails places:import     # refresh the UK places people can search for
bin/rails refresh:report    # when each gem chain's new showings appeared (see "Refreshes")
bin/rails films:verify_all  # queue a TMDB lookup for every unverified film (needs bin/jobs)
bin/rails films:refresh_all # queue a TMDB details refresh for every verified film (needs bin/jobs)
```

`scrape:all` prints the chain, its status, the counts created, updated and
skipped, and the error if it failed. Showings that haven't changed are left
alone and not counted. A chain that fails does not stop the next.
Imports fetch only active cinemas that someone follows, with or without an account,
a year ahead (today to today + 364, London dates), so early pre-sales are picked up.
ODEON and Cineworld are asked only for the days they list.
`scrape:due` imports just the cinemas that are followed, active,
have a `site_slug`, and were never scraped or last scraped longer ago than their
chain's `refresh_interval_hours`; it prints the same line per chain and skips
chains with nothing due.

Both take an optional comma-separated list of chain slugs and import only those
active chains; an unknown slug aborts before anything is imported. Quote the brackets, as in the commands above.

Skipped rows are the ones that can't be used, mostly a title that matches no
film. Unmatched titles are kept as `FilmAlias` rows with no film, and the home
page tells admins how many there are. A venue with no cinema row is never asked for,
so its rows aren't counted at all.

## The films pages

Two walls of posters for the films on at your cinemas, those with the most showings
first. Only showings not yet started are listed. A switch at the top goes between
them, keeping the filters:

- **By day**, `/`: the films on one day.
- **All films**, `/films`: every film with a showing to come, once each.

To someone following no cinemas, both show the location search instead, and a film's
own pages say "Follow a cinema to see its times."

What they show:

- **Days.** By day's row always has today and the next 13 days, then only the later
  days with something on, up to a year ahead, with "…" marking skipped days.
- **Filters.** "Premium screens" (see below), "Subtitled", "Audio described" and
  "Re-releases" (showings whose release is labelled one). They combine: a showing
  must match every one chosen. Clicking one adds it, or takes it off again, and "All
  showings" clears them. They narrow the wall, each film's times and the days in a
  film's own row. In By day's row they narrow only the later days: today and the next
  13 always stay. All films dims a filter that would leave nothing; By day never does,
  as another day may have something.
- **Address.** The day and filters are kept in it, the filters separated by commas
  (`/?day=2027-03-05&only=premium,subtitled`). `/films` takes only filters.
- **Posters.** The film's title is underneath, cut off after two lines. All films
  adds "From 13 Feb" when a film has nothing on in the next 7 days, today included
  (nothing that matches, if filters are chosen).
  Only TMDB's poster path is stored (`films.poster_path`). Browsers load the images
  straight from TMDB, and a film without one gets a coloured tile.
- **Times.** Clicking a poster opens the film's own page in a row under it:
  `/films/:id` on By day, for that day's times, and `/films/:id/days` on All films.
  Once the page has loaded, the times for posters on screen are fetched before any
  click, two at a time, unless the browser asks to save data.
  If a clicked poster's times fail to load, its row says so and offers "Try again".

**A film's days.** `/films/:id/days` has a row of only the days the film is on, up to
a year ahead, then the times on one of them: `?day=` if the film is on that day, or
else its first. A film on for one day has no row.

Each day is a link into a Turbo Frame holding only the chosen day, so picking one
leaves the page, the row and the keyboard focus where they were.
`film_days_controller.js` marks the day, makes sure the last one picked wins, and
offers "Try again" if it doesn't load.

Without JavaScript, posters and days are plain links to those pages.

On the film's own page the address follows the day, so reloading or coming back shows
the same one. The controller changes it through Turbo's own history object, not with
`data-turbo-action`, which stops Turbo managing scrolling: the next page would open
part way down, and Back would lose your place. That uses parts of Turbo that aren't
documented, so `test/system/film_days_test.rb` checks it: the next page opens at the
top, and Back returns to the same place and day. Run the browser tests whenever Turbo
is upgraded.

## Browser tests

`bin/rails test:system` runs the tests in `test/system/` in headless Chrome. They
are for what the films pages' JavaScript does, which `bin/rails test` can't check.
GitHub runs them as a separate job, and keeps screenshots of any that fail; here those
go in `tmp/screenshots`.

Selenium uses the Chrome you have, or else downloads one to `~/.cache/selenium` the
first time, along with its driver.

To add one, make a `test/system/*_test.rb` that requires `application_system_test_case`
and inherits from `ApplicationSystemTestCase`. Each test starts signed in as Sam, who
follows ODEON Hull, at noon on 1 June 2027 with nothing showing.
`show(films(:vertigo), 6, 2)` adds a showing there on 2 June at 19:00. Chrome can
reach only the test server.

Steps that several files need are in that class, such as `use_phone_screen`, or for the
walls in `test/support/film_wall_steps.rb`.

Don't sleep to wait for something: Capybara's assertions wait by themselves, and
`Replies` controls when and how the server answers.

```ruby
Replies.hold(%r{/films/\d+})       # keep these waiting, for up to 10 seconds
Replies.release                    # let them go
Replies.fail("/films", status: 500)
Replies.cut_off("/films")          # drop the connection half way through
Replies.clear("/films")            # back to normal
Replies.requests                   # every path asked for so far, assets too
```

A String must be the whole path with its query; a Regexp can match any part. All of it
is reset after each test.

## Structure

- `app/services/scrapers/`: fetch. A scraper turns a chain's listings into
  `ShowingData` and never touches the database. It must raise on failure, never
  return an empty list to mean "failed", because empty means "nothing is on".
  `Registry` maps `Chain#scraper_key` to a class; `CinebaseChain` translates the chain gems' performances.
- `app/services/chain_gems.rb`, `chain_gem.rb`: the settings of each chain read
  through a gem (slug, name, film id scheme, token, how a cinema is named).
  `Scrapers::CinebaseChain` is the scraper registered for all five.
- `app/services/cinemas/sync.rb`: `Cinemas::Sync` mirrors one chain's cinema
  list into that chain's cinemas (run by `cinemas:sync`).
- `app/services/films/`: interpret. `TitleNormalizer` cleans a raw title,
  `Matcher` finds the film for it, and `KindInference` decides whether a
  showing is a re-release, preview, special and so on. `RefreshDetails` copies
  TMDB's current details onto a film.
- `app/jobs/films/`: `VerifyJob` looks a film up on TMDB; `RetryUnverifiedJob`
  queues it again daily for films still unverified. `RefreshDetailsJob` asks
  about a verified film again; `RefreshDueJob` queues it daily for those due.
- `app/jobs/users/`: `DeleteOldGuestsJob` deletes guests not seen for 90 days.
- `app/jobs/showings/`: `RefreshCinemaJob` imports one cinema (locked per
  cinema, skipped if scraped or attempted within its chain's window unless forced);
  `RefreshChainJob` queues a forced cinema job per followed cinema of a chain.
- `app/services/showings/queue_refresh.rb`: queues cinema refreshes on a named
  queue. `publish_report.rb` counts when a chain's new showings appeared.
- `app/controllers/concerns/`: `remembers_guests.rb` finds who is looking and moves
  a guest's cinemas to their account. `refreshes_followed_cinemas.rb` is the refresh
  on a visit.
- `config/queue.yml`, `config/recurring.yml`: the workers and the schedule.
- `app/services/releases/resolver.rb`: finds or makes the release (one spell of
  a film in cinemas) a showing belongs to.
- `app/services/showings/importer.rb`: store. The only code that writes
  showings. Each run is recorded as a `ScrapeRun`, and a failed run rolls back
  its changes so good listings aren't lost.
- `app/queries/films_showing_query.rb`: the films on at some cinemas, on a day or
  on any, a film's times, the days with something on, and the filters worth adding.
- `app/queries/followed_showings_query.rb`: the showings at the cinemas a user or
  guest follows, by days and kind.
- `app/queries/nearby_cinemas_query.rb`: the cinemas within a radius of a point.
  The only place the distance SQL is used.
- `app/services/locations/search.rb`: what someone typed, as points to search
  around: places from the `places` table, postcodes from `app/services/postcodes/`.
  `found.rb` is what it returns.
- `app/services/places/`: downloads and imports the places.
- `app/controllers/films_controller.rb` and `app/views/films/`: the two walls of
  films, and each film's days and times, with `app/helpers/films_helper.rb`. The
  browser side is `film_wall_controller.js` (opening and loading times),
  `film_days_controller.js` (swapping a film's day) and
  `current_in_view_controller.js` (scrolls a day row to the current choice).
- `app/controllers/cinemas_controller.rb`, `follows_controller.rb` and
  `app/views/cinemas/`: finding and following cinemas. The browser side is
  `location_controller.js`, `map_controller.js` and `suggestions_controller.js`.
- `app/controllers/places_controller.rb` and `app/views/places/`: the places
  suggested while typing.
- `app/controllers/admin/`: the admin pages, so far the list of films awaiting
  a choice between TMDB candidates.
- `lib/tasks/scrape.rake`, `lib/tasks/cinemas.rake`, `lib/tasks/films.rake`, `lib/tasks/places.rake`, `lib/tasks/refresh.rake`: the tasks above.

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
   followed cinemas, so an unfollowed cinema is never scraped.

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

Each gem chain's `scraper_key` is its own slug (`odeon`, `vue`, `cineworld`,
`everyman`, `showcase`).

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
Everyman York (`X06TJ`) and Showcase Leeds (`X06JK`). The demo user follows all
five.

`scrape:all` and `scrape:due` import these chains for real through the gems, so
they need the network and, for ODEON and Cineworld,
curl-impersonate.

## Finding and following cinemas

`/cinemas` lists the cinemas you follow, each with a way to unfollow it, and finds
others around a location, and `/` shows what's on at the ones
you follow. Following is the only choice anyone makes about a cinema.

A location comes from the search box, the browser, or a click on the map:

- **Places** (towns, cities, villages, districts) are searched in our own `places`
  table. `places:import` fills it from [GeoNames](https://www.geonames.org/) (CC BY
  4.0, credited on the page). Run it once, then once or twice a year; a failed
  import changes nothing.
  - **While typing**, from two letters, up to 10 places drop down, largest first:
    any word of the name starts that way, or another name is exactly that.
    Postcodes and close spellings aren't suggested.
  - **On Enter**, exact names come first: the search goes to the largest, with the
    others under "Or did you mean". With none, it tries names with a word that
    starts that way, then close spellings: one goes straight there, several are
    listed under "Which one?".
- **Postcodes**, whole or just the first half (`HU1`), are looked up on
  [postcodes.io](https://postcodes.io/), which needs no key. Place search still
  works when it's down.
- **The browser** shares a location only over HTTPS or on localhost.
- **The map** is Leaflet (vendored) with OpenStreetMap's public tiles, whose policy
  allows light use only.

The location stays in the page address. It is never saved, and is filtered from
the logs.

```ruby
Locations::Search.call("leeds")                      # best (or nil) and others; raises Postcodes::Error
NearbyCinemasQuery.new(latitude:, longitude:, radius: 10).results   # each with distance_miles
user.follow(cinema)                                  # also queues its first refresh
FollowedShowingsQuery.new(user:, days: 7).by_day
```

## Guests

Cinemas can be followed without an account. The first follow makes a guest, a `users`
row with no email or password, and gives the browser a signed cookie that only ever
finds guests. A visit without a follow makes nothing.

- A guest follows at most 30 cinemas. Accounts have no limit.
- One connection can make 30 new guests an hour. Each server process counts them in
  memory, so that addresses never reach the database.
- A guest is deleted once 90 days have passed since their last visit, by a daily job.
- Signing up or in moves the guest's cinemas to the account.

In controllers and views, `viewer` is the account, or else the guest, or `nil`. Use it
for anything a guest can do, such as following. `current_user` is only ever an
account: use it for anything that needs one, such as the admin pages.

## Refreshes

Listings refresh in the background, so `bin/jobs` must run beside the server
(`bin/dev` in one terminal, `bin/jobs` in another); jobs queued while it isn't
running wait in the queue database.

Queues are named for how soon their jobs should run:

- `within_5_seconds`: refreshing the cinemas someone has just followed or is
  visiting. It has its own worker, polling every second.
- `within_5_minutes`: `Films::VerifyJob` (TMDB lookups) and the visit refreshes
  beyond the cap below.
- `within_1_hour`: the scheduled chain refreshes (`Showings::RefreshChainJob`
  and the cinema jobs it queues).
- `within_1_day`: `Films::RetryUnverifiedJob`, `Films::RefreshDueJob`,
  `Films::RefreshDetailsJob`, `Users::DeleteOldGuestsJob` and Solid Queue's own
  cleanup.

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

- Following a cinema queues it on `within_5_seconds`.
- The first page load after 30 minutes away, by a user or a guest, queues their stale
  followed cinemas: up to 10 on `within_5_seconds`, the rest on `within_5_minutes`.
  Turbo Frame requests don't count.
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
FollowedShowingsQuery.new(user:, film:, premium: true).results
```

They only know what has been imported: followed cinemas, up to a year ahead.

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
runtime, certificate, synopsis and poster, merging into any film that already
holds that id), stores up to three possible matches as `FilmCandidate` rows when
it can't tell, or leaves the film unverified when nothing looks like it. TMDB
errors are retried. Jobs only run while `bin/jobs` does; jobs queued while it
isn't running wait in the queue database.

A match needs the same title, a year at most one out and a runtime within 10
minutes. An unknown year or runtime is let through, but not both. If several TMDB
films fit and just one has exactly our runtime, that one is chosen. Stage broadcasts
("NT Live: ...", "RBO Cinema Season ...") are never matched automatically, as TMDB has
other productions of the same show: an admin chooses.

Admins (`users.admin`; the seeded demo user is one) can settle borderline
matches at `/admin/film_reviews`: pick the right TMDB film for each unverified
film, or "None of these" to leave it unverified. Each film shows the cinemas' own
posters to compare, and links to every chain's next booking page. Everyone else
gets a 404.

The cinemas' posters come with their showings and are kept with each chain's title
for the film (`film_aliases.poster_url`). Cineworld gives none. Browsers load them
straight from the chains, so they are only shown to admins.

Every day at 4am `Films::RetryUnverifiedJob` queues a lookup again for each
unverified film that hasn't been checked in the last 24 hours and isn't waiting
on a choice between candidates (it does nothing without a token).

**Terms.** The TMDB logo and credit in the site's footer
(`app/views/layouts/_footer.html.erb`) must stay. Nothing of theirs may be kept
longer than 6 months. Commercial use needs a paid agreement with TMDB.

TMDB's details change, so every day at 4:30am `Films::RefreshDueJob` queues
`Films::RefreshDetailsJob` for each verified film not checked in the last 30 days
(nothing without a token). It saves the title, year, runtime, certificate,
synopsis and poster, keeping ours where TMDB has none, and never merges films.
`bin/rails films:refresh_all` queues it for every verified film at once: run it
once after deploying the films page, so existing films get posters. The daily job
doesn't refresh the candidates stored for films awaiting review.

## "Until at least"

A release's `ends_on` is the last showing we know about so far, not an end date:
chains mostly publish only a week or two ahead, and a film can be held over. So
never say a film "ends" on that date. No page shows a release's dates at present.

When a run no longer sees a showing at a cinema it covered, the showing is
withdrawn, and the release's dates shrink to the showings that are still live.
