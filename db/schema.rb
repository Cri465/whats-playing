# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[8.1].define(version: 2026_10_01_140938) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"
  enable_extension "pg_trgm"

  create_table "chains", force: :cascade do |t|
    t.string "name", null: false
    t.string "slug", null: false
    t.string "scraper_key", null: false
    t.string "base_url", null: false
    t.boolean "active", default: true, null: false
    t.integer "refresh_interval_hours", default: 24, null: false
    t.datetime "robots_checked_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["slug"], name: "index_chains_on_slug", unique: true
  end

  create_table "cinemas", force: :cascade do |t|
    t.bigint "chain_id", null: false
    t.string "name", null: false
    t.string "site_slug"
    t.string "address"
    t.string "postcode"
    t.decimal "latitude", precision: 9, scale: 6
    t.decimal "longitude", precision: 9, scale: 6
    t.boolean "active", default: true, null: false
    t.datetime "last_scraped_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["chain_id", "site_slug"], name: "index_cinemas_on_chain_id_and_site_slug", unique: true, where: "(site_slug IS NOT NULL)"
    t.index ["chain_id"], name: "index_cinemas_on_chain_id"
    t.index ["latitude", "longitude"], name: "index_cinemas_on_latitude_and_longitude"
  end

  create_table "film_aliases", force: :cascade do |t|
    t.bigint "film_id"
    t.bigint "source_chain_id"
    t.string "raw_title", null: false
    t.decimal "confidence", precision: 4, scale: 3, default: "0.0", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["film_id"], name: "index_film_aliases_on_film_id"
    t.index ["raw_title", "source_chain_id"], name: "index_film_aliases_on_raw_title_and_source_chain_id", unique: true, where: "(source_chain_id IS NOT NULL)"
    t.index ["raw_title"], name: "index_film_aliases_on_raw_title", unique: true, where: "(source_chain_id IS NULL)"
    t.index ["source_chain_id"], name: "index_film_aliases_on_source_chain_id"
  end

  create_table "films", force: :cascade do |t|
    t.string "title", null: false
    t.string "normalized_title", null: false
    t.integer "year"
    t.integer "runtime_minutes"
    t.string "certificate"
    t.integer "tmdb_id"
    t.text "synopsis"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["normalized_title", "year"], name: "index_films_on_normalized_title_and_year", unique: true, where: "(year IS NOT NULL)"
    t.index ["normalized_title"], name: "index_films_on_normalized_title", unique: true, where: "(year IS NULL)"
    t.index ["normalized_title"], name: "index_films_on_normalized_title_trgm", opclass: :gin_trgm_ops, using: :gin
    t.index ["tmdb_id"], name: "index_films_on_tmdb_id", unique: true, where: "(tmdb_id IS NOT NULL)"
  end

  create_table "releases", force: :cascade do |t|
    t.bigint "film_id", null: false
    t.string "kind", null: false
    t.string "label"
    t.date "starts_on", null: false
    t.date "ends_on", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["film_id", "kind", "starts_on"], name: "index_releases_on_film_id_and_kind_and_starts_on"
    t.index ["film_id"], name: "index_releases_on_film_id"
    t.index ["kind", "ends_on"], name: "index_releases_on_kind_and_ends_on"
  end

  create_table "scrape_runs", force: :cascade do |t|
    t.bigint "chain_id", null: false
    t.string "status", default: "running", null: false
    t.datetime "started_at"
    t.datetime "finished_at"
    t.integer "showings_created", default: 0, null: false
    t.integer "showings_updated", default: 0, null: false
    t.integer "showings_skipped", default: 0, null: false
    t.text "error_message"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["chain_id", "status", "started_at"], name: "index_scrape_runs_on_chain_id_and_status_and_started_at"
    t.index ["chain_id"], name: "index_scrape_runs_on_chain_id"
  end

  create_table "showings", force: :cascade do |t|
    t.bigint "release_id", null: false
    t.bigint "cinema_id", null: false
    t.bigint "scrape_run_id"
    t.datetime "starts_at", null: false
    t.string "screen_name", default: "", null: false
    t.string "formats", default: [], null: false, array: true
    t.string "booking_url"
    t.string "external_id"
    t.datetime "withdrawn_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["cinema_id", "external_id"], name: "index_showings_on_cinema_id_and_external_id", where: "(external_id IS NOT NULL)"
    t.index ["cinema_id", "release_id", "starts_at", "screen_name"], name: "index_showings_uniqueness", unique: true
    t.index ["cinema_id", "starts_at"], name: "index_showings_on_cinema_id_and_starts_at"
    t.index ["cinema_id"], name: "index_showings_on_cinema_id"
    t.index ["release_id"], name: "index_showings_on_release_id"
    t.index ["scrape_run_id"], name: "index_showings_on_scrape_run_id"
  end

  create_table "user_cinemas", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.bigint "cinema_id", null: false
    t.boolean "favourite", default: false, null: false
    t.boolean "muted", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["cinema_id"], name: "index_user_cinemas_on_cinema_id"
    t.index ["user_id", "cinema_id"], name: "index_user_cinemas_on_user_id_and_cinema_id", unique: true
    t.index ["user_id"], name: "index_user_cinemas_on_user_id"
  end

  create_table "user_films", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.bigint "film_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["film_id"], name: "index_user_films_on_film_id"
    t.index ["user_id", "film_id"], name: "index_user_films_on_user_id_and_film_id", unique: true
    t.index ["user_id"], name: "index_user_films_on_user_id"
  end

  create_table "users", force: :cascade do |t|
    t.string "email", default: "", null: false
    t.string "encrypted_password", default: "", null: false
    t.string "reset_password_token"
    t.datetime "reset_password_sent_at"
    t.datetime "remember_created_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "home_postcode"
    t.decimal "home_latitude", precision: 9, scale: 6
    t.decimal "home_longitude", precision: 9, scale: 6
    t.integer "search_radius_miles", default: 10, null: false
    t.index ["email"], name: "index_users_on_email", unique: true
    t.index ["reset_password_token"], name: "index_users_on_reset_password_token", unique: true
  end

  add_foreign_key "cinemas", "chains"
  add_foreign_key "film_aliases", "chains", column: "source_chain_id"
  add_foreign_key "film_aliases", "films"
  add_foreign_key "releases", "films"
  add_foreign_key "scrape_runs", "chains"
  add_foreign_key "showings", "cinemas"
  add_foreign_key "showings", "releases"
  add_foreign_key "showings", "scrape_runs"
  add_foreign_key "user_cinemas", "cinemas"
  add_foreign_key "user_cinemas", "users"
  add_foreign_key "user_films", "films"
  add_foreign_key "user_films", "users"
end
