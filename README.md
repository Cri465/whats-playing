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
