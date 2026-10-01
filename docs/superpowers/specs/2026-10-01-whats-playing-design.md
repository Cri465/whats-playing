# What's Playing — Phase 1 Design

Date: 2026-10-01
Status: approved for planning

## Problem

UK cinema chains publish listings only on their own sites. Finding
re-releases, 70mm screenings, one-off Q&A showings and limited runs means
checking Picturehouse, Curzon, Vue, Cineworld and Odeon separately, every
week. Ordinary wide releases are easy to find anywhere; the interesting
screenings are the ones that are hard to find and that sell out.

What's Playing aggregates listings for cinemas near a user and makes
special screenings a filter rather than a hunt.

## Intended outcome

A user registers, says where they are and how far they will travel,
follows the cinemas they care about, and sees one week's listings across
all of them, with re-releases and limited screenings marked.

## Scope of phase 1

In scope:

- Rails 8 application skeleton.
- Full schema and models for users, chains, cinemas, films, releases,
  showings and scrape provenance.
- Devise authentication, multi-user from the start.
- Radius search over cinema coordinates (Haversine, no PostGIS).
- The scraper seam: an abstract scraper interface, a registry, and a
  fixture-backed scraper that reads committed files instead of the network.
- Title normalization and film matching.
- A deliberately plain HTML page listing showings near the current user.
- Tests for every unit above.

Out of scope, deferred by phase:

- Any real network scraping (phase 2).
- Google Places lookup and geocoding (phase 3).
- Designed interface (phase 4).
- Notifications and alerting (later).
- TMDB enrichment (phase 2, slots into the matcher cascade).
- Recurring scheduled jobs (phase 2, with the real scrapers).

Success criterion for phase 1: seed two chains and around eight real
London venues with true coordinates, run the fixture scraper for both,
request `/showings?radius=5&days=7`, and see a week of listings grouped by
day with at least one screening flagged as a re-release. That path
exercises every boundary in the design.

## Stack

Rails 8, PostgreSQL, Devise, minitest with fixtures, Propshaft and import
maps, Solid Queue. Standard `rails new` defaults; not API-only, because
later phases serve HTML. Postgres extension `pg_trgm` for fuzzy title
matching.

## Data model

```
User          devise fields, home_postcode, home_latitude,
              home_longitude, search_radius_miles (default 10)
Chain         name, slug, scraper_key, base_url, active,
              refresh_interval_hours (default 24), robots_checked_at
Cinema        chain, name, site_slug, address, postcode,
              latitude, longitude, active, last_scraped_at
Film          title, normalized_title, year, runtime_minutes,
              certificate, tmdb_id, synopsis
FilmAlias     film (nullable), raw_title, source_chain (nullable),
              confidence
Release       film, kind, label, starts_on, ends_on
Showing       release, cinema, starts_at, screen_name,
              formats (string array), booking_url, external_id,
              scrape_run, withdrawn_at
ScrapeRun     chain, status, started_at, finished_at,
              showings_created, showings_updated, error_message
UserFilm      user, film            — watchlist
UserCinema    user, cinema, favourite, muted
```

### Film identity

A `Film` is the work. A `Release` is a theatrical engagement of that work,
with `kind` in `wide`, `limited`, `re_release`, `preview`, `special`.
Showings belong to a Release, so "re-releases near me this week" is a
column filter rather than a heuristic. One Film has many Releases over its
lifetime.

`FilmAlias` records the raw title string a chain's site used, pointing at
the Film it resolved to. `raw_title` is unique per source chain. A miss
creates an alias row with a null `film_id`, which a later matching pass
resolves; scraping never blocks on film identity.

`normalized_title` is a stored column, unique with `year`, produced by
`Films::TitleNormalizer`.

Note on terminology: "run" is avoided throughout this document because it
would otherwise name two unrelated things. `ScrapeRun` is one execution of
one scraper and concerns provenance only; `Release` is a theatrical
engagement and concerns a film's life in cinemas. The two never interact
beyond `Showing` carrying a `scrape_run_id`.

### Releases

A `Release` groups showings into one engagement. It is derived from
showings, never from aliases: `FilmAlias` answers "which film is this,"
dates answer "which engagement is this." Keeping those separate is what
lets the matcher ignore time entirely.

Derivation, performed by `Showings::Importer` once it has a film and an
inferred `kind`:

1. Look for an existing Release for that `(film, kind)` whose date window
   contains or abuts the showing's date.
2. Found — attach the showing, widening `ends_on` if the showing is later.
3. Not found — create a Release with `starts_on` and `ends_on` both set to
   the showing's date.

Two rules make this deterministic:

- **Keyed by `(film, kind)`.** A film playing an ordinary week while also
  having a single 70mm screening is two Releases. That is intended: the
  special engagement must be filterable on its own.
- **A 21-day gap closes a Release.** If the nearest known showing for that
  `(film, kind)` is more than 21 days away, create a new Release rather
  than widening the existing one. Without this, a 2026 re-release and a
  2029 re-release of the same film would collapse into one Release
  spanning three years. The threshold is a bound on *silence between
  consecutive showings*, not on an engagement's length — it is safely
  longer than any internal gap in a real engagement and far shorter than
  the interval between re-releases.

Nothing assumes a fixed duration. `starts_on` and `ends_on` are the
earliest and latest observed showing dates: a one-night Q&A has a one-day
window, a wide release may span months. A long engagement never trips the
gap threshold, because no two of its consecutive showings are 21 days
apart.

**`ends_on` means "last showing currently known," not "closing date."**
Chains publish a rolling window two to three weeks ahead, so an engagement
in rude health always appears to end soon — that is the publishing horizon,
not a closure. Consequently the interface must render this as "showing
until at least 14 October" and never "ends 14 October." Treating the
horizon as a closing date would make every healthy engagement look like it
is about to end, which is precisely the false alarm this application
exists to avoid.

This derivation is inference and will occasionally be wrong: an engagement
that pauses for four weeks and resumes becomes two Releases. That is
acceptable, because `Release` exists to answer "is this special, and when
can I see it," and two adjacent Releases still answer it correctly.

### Geography

Cinemas and users carry decimal `latitude` and `longitude`. Radius search
is Haversine in SQL, isolated in `lib/geo/haversine.rb` and consumed only
through `ShowingsNearQuery`. No PostGIS: UK cinemas number in the
hundreds, and Haversine over that is fast and portable.

Phase 3 adds Google Places, which fills the same coordinate columns the
seeds fill in phase 1. No schema change.

### Showings

`Showing` belongs to both `Release` and `Cinema`. Cinema is denormalized
onto Showing rather than reached through Release because every query of
interest starts from geography. Indexed `(cinema_id, starts_at)`.

Unique index on `(cinema_id, release_id, starts_at, screen_name)` makes
re-scrapes idempotent through upsert. `external_id` is indexed separately
and used where a chain exposes stable identifiers.

No `Screen` table. Chains report auditorium names inconsistently, and what
matters is the format, not the room. `screen_name` is free text;
`formats` is a string array holding `IMAX`, `70mm`, `Dolby`, `subtitled`
and similar. It is named `formats` rather than `attributes` because
`attributes` is a core ActiveRecord method and a column of that name would
shadow it.

No price on Showing. Chains vary too much and it does not affect the
decision the app supports.

Deliberately absent: Screen, Booking, Review, Genre, Person. None serve
"what is on near me this week."

## Structure

```
app/models/                   thin AR models; validations, associations, scopes
app/queries/
  showings_near_query.rb      radius, date range and kind filters
app/scrapers/
  base.rb                     abstract; #fetch_showings(cinemas) -> [ShowingData]
  fixture.rb                  reads test/fixtures/files/*.json
  registry.rb                 scraper_key -> class
  showing_data.rb             Data.define value object, no AR
app/services/
  showings/importer.rb        ShowingData[] -> upserted Showings, within a ScrapeRun
  films/matcher.rb            raw_title -> Film
  films/title_normalizer.rb   pure function; clean title plus stripped tokens
lib/geo/haversine.rb          distance SQL fragment and Ruby distance
```

Boundaries:

- Scrapers return `ShowingData` value objects and touch no database. A
  scraper is a pure function from a fetched document to structs, testable
  against a fixture with no ActiveRecord setup.
- `Showings::Importer` is the only writer of Showings. It owns the upsert,
  the `ScrapeRun` bookkeeping, and the call into `Films::Matcher`. Every
  future scraper reuses it unchanged.
- `ShowingsNearQuery` is the only place Haversine SQL appears.

That fetch / interpret / store split is the central bet of phase 1: adding
a fourth chain should be one new file under `app/scrapers/` and nothing
else.

## Scraper seam

`Chain.scraper_key` selects the scraper class, because one chain's site is
one document shape across all its venues. `Chain.base_url` holds the site
root.

`Cinema.site_slug` holds only that chain's own opaque identifier for the
venue — a path slug for Picturehouse (`the-ritzy`), a numeric ID for Vue.
The scraper constructs URLs from it:

```ruby
class Scrapers::Picturehouse < Scrapers::Base
  def listings_url(cinema)
    "#{cinema.chain.base_url}/cinema/#{cinema.site_slug}/whats-on"
  end
end
```

URL construction belongs to the scraper, not the data. A chain
redesigning its URL scheme is a one-method change rather than a migration
across every venue row.

`site_slug` is nullable and unique per chain. Nullable is a legitimate
state: phase 3 will discover venues through Google Places that no scraper
maps yet, and such a Cinema is known-but-unscrapable, not broken.

`Base#fetch_showings` takes a collection of cinemas, not one. Some chains
(Cineworld, Odeon) expose a single endpoint covering all venues;
per-venue scrapers loop internally, bulk scrapers make one call, and both
sit behind one interface.

## Refresh policy

A cinema becomes scrapable when any user follows it, so `UserCinema` is
load-bearing rather than a convenience. `Cinema.due_for_refresh` selects
followed cinemas whose `last_scraped_at` is older than their chain's
`refresh_interval_hours`.

Daily is the default because UK chains publish on a Friday-to-Thursday
week and load the following week between Monday and Wednesday. Listings
change weekly; hourly polling multiplies traffic for data that was
identical the previous twenty-three times. The interval is a column, not
a constant, so a chain needing six hours is a data change.

Work is staggered across the day rather than run as a single nightly
batch.

Phase 1 builds the schema and the `due_for_refresh` scope with tests. The
recurring job itself belongs with the real scrapers in phase 2;
scheduling a fixture scraper against a static file verifies nothing.

Politeness, built in from the start because retrofitting it after being
blocked is painful:

- A `User-Agent` identifying the application with a contact address.
- A per-chain rate limit: one chain's venues fetched in sequence with a
  delay, never in parallel.
- `robots.txt` honoured, with `Chain.robots_checked_at` recording the last
  check.

## Film matching

`Films::Matcher` runs a cascade and stops at the first confident hit:

1. `Films::TitleNormalizer` — downcase, strip punctuation and bracketed
   trailers, move leading articles, remove known decorations
   (`re-release`, `4K`, `4K restoration`, `remastered`, `anniversary`,
   `Nth anniversary`, `director's cut`, `extended edition`, `in 70mm`,
   `IMAX`, `single screening`, `subtitled`, `relaxed screening`,
   `parent & baby`, `Q&A`, bare dates). Extract a year where present.
2. Exact match on `(normalized_title, year)`, then on `normalized_title`
   alone where exactly one Film carries it.
3. Trigram similarity through `pg_trgm`:
   `similarity(normalized_title, ?) > 0.85`.
4. Miss — create a `FilmAlias` with null `film_id` for the review queue.

Phase 2 inserts a TMDB title-and-year search between steps 3 and 4. An
external authority on whether a film exists beats local fuzzy matching and
populates `tmdb_id`, runtime and certificate at the same time.

Vector embeddings are rejected. Film titles are short proper nouns, and
the pairs that must stay distinct are exactly those embeddings score as
near-identical: `Alien` against `Aliens` against `Alien: Romulus`, `Dune`
against `Dune: Part Two`. Semantic similarity is the wrong axis. The pairs
that should join differ only by string noise, which normalization handles
directly.

### Inferring `kind`

Decoration tokens give `kind` when present: `Q&A` and `relaxed screening`
imply `special`, `preview` implies `preview`, `4K restoration`,
`remastered` and `anniversary` imply `re_release`.

Chains frequently list a re-release as a bare title with no decoration at
all, so a fallback is required: **if the Film's `year` is known and falls
more than two years before the showing's date, default `kind` to
`re_release`.** A 1958 film screening in 2026 is a re-release however the
site titled it. Decoration tokens, where present, override the fallback
with something more specific.

The fallback depends on `Film.year` being populated — taken from the title
where the site includes it, and filled reliably by TMDB in phase 2. A
seeded Film with no year falls back to `wide`, which is the safe wrong
answer: the showing still appears in listings, merely unflagged.

`TitleNormalizer` returns both the cleaned title and the tokens it
stripped. Those tokens are the highest-signal data in the system for this
problem: `4K restoration`, `anniversary`, `in 70mm` and `Q&A` are how a
showing is known to be a re-release or a one-off. `Showings::Importer`
uses them to set `Release.kind` and populate `Showing.formats`. The
noise that breaks matching is the same noise that answers "what is special
this week."

## Failure handling

A scrape succeeds or fails per chain and never half-commits. `Importer`
wraps each run in a transaction. On failure the `ScrapeRun` records
`failed` with `error_message` and existing Showings are untouched: stale
data beats missing data, since a week-old listing is useful and an empty
page is not.

Showings absent from the latest successful `ScrapeRun` for a cinema are soft-pruned
by setting `withdrawn_at`, not deleted, so a cancelled screening leaves a
trace rather than vanishing.

An unmatched film never fails a run. The matcher records an unmatched
alias and the importer skips that showing. Phase 1 surfaces the backlog as
a count; resolving it is phase 2.

## Testing

In the order to be written:

1. `Geo::Haversine` — known UK coordinate pairs against known distances in
   miles.
2. `Films::TitleNormalizer` — a table of roughly thirty real chain-site
   titles with expected cleaned title, year, inferred kind and formats.
3. `ShowingsNearQuery` — venues at plotted distances; radius boundary
   includes and excludes correctly, date range clamps, `kind` filter
   isolates re-releases.
4. `Films::Matcher` — alias hit, normalized hit, punctuation and
   leading-article cases, trigram hit, miss creating an unmatched alias.
5. Release derivation — a showing within the gap threshold attaches and
   widens `ends_on`; a showing beyond it creates a second Release; the same
   film with two different `kind` values yields two Releases; a re-release
   three years after an earlier one is a separate Release even when the
   alias already exists; `kind` falls back to `re_release` from
   `Film.year`, and to `wide` when the year is unknown.
6. `Showings::Importer` — fixture in, Showings out; re-running the same
   fixture creates no duplicates, which is the real test of the unique
   index; a raising scraper leaves prior data intact and marks the
   `ScrapeRun` failed; withdrawn showings are flagged, not deleted.
7. `Cinema.due_for_refresh` — interval honoured, unfollowed cinemas
   excluded.
8. Model validations, and one controller test for `ShowingsController#index`.

## Interface

One `ShowingsController#index`: plain ERB, `radius` and `days` params,
grouped by day, re-releases and special formats flagged. Deliberately
unstyled. It proves the query works end to end and gives phase 4 something
to replace rather than invent.
