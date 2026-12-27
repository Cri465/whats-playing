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

ActiveRecord::Schema[8.1].define(version: 2026_12_27_190000) do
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
    t.integer "refresh_window_minutes", default: 60, null: false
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
    t.string "listings_url"
    t.datetime "refresh_attempted_at"
    t.datetime "first_scraped_at"
    t.index ["chain_id", "site_slug"], name: "index_cinemas_on_chain_id_and_site_slug", unique: true
    t.index ["chain_id"], name: "index_cinemas_on_chain_id"
  end

  create_table "film_aliases", force: :cascade do |t|
    t.string "raw_title", null: false
    t.bigint "source_chain_id"
    t.bigint "film_id"
    t.float "confidence", default: 0.0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "poster_url"
    t.index ["film_id"], name: "index_film_aliases_on_film_id"
    t.index ["raw_title"], name: "index_film_aliases_on_raw_title_without_chain", unique: true, where: "(source_chain_id IS NULL)"
    t.index ["source_chain_id", "raw_title"], name: "index_film_aliases_on_source_chain_id_and_raw_title", unique: true
    t.index ["source_chain_id"], name: "index_film_aliases_on_source_chain_id"
  end

  create_table "film_candidates", force: :cascade do |t|
    t.bigint "film_id", null: false
    t.string "tmdb_id", null: false
    t.string "title", null: false
    t.integer "year"
    t.integer "runtime_minutes"
    t.string "poster_path"
    t.string "status", default: "pending", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["film_id", "tmdb_id"], name: "index_film_candidates_on_film_id_and_tmdb_id", unique: true
    t.index ["film_id"], name: "index_film_candidates_on_film_id"
  end

  create_table "film_identifiers", force: :cascade do |t|
    t.bigint "film_id", null: false
    t.string "scheme", null: false
    t.string "value", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["film_id"], name: "index_film_identifiers_on_film_id"
    t.index ["scheme", "value"], name: "index_film_identifiers_on_scheme_and_value", unique: true
  end

  create_table "films", force: :cascade do |t|
    t.string "title", null: false
    t.string "normalized_title", null: false
    t.integer "year"
    t.integer "runtime_minutes"
    t.string "certificate"
    t.string "tmdb_id"
    t.text "synopsis"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "tmdb_checked_at"
    t.string "poster_path"
    t.index ["normalized_title", "year"], name: "index_films_on_normalized_title_and_year", unique: true, where: "(tmdb_id IS NULL)"
    t.index ["normalized_title"], name: "index_films_on_normalized_title_trgm", opclass: :gin_trgm_ops, using: :gin
    t.index ["normalized_title"], name: "index_films_on_normalized_title_without_year", unique: true, where: "((year IS NULL) AND (tmdb_id IS NULL))"
    t.index ["tmdb_id"], name: "index_films_on_tmdb_id", unique: true
  end

  create_table "places", force: :cascade do |t|
    t.integer "geonames_id", null: false
    t.string "name", null: false
    t.string "normalized_name", null: false
    t.string "names", default: [], null: false, array: true
    t.string "area"
    t.string "nation", null: false
    t.bigint "population", default: 0, null: false
    t.decimal "latitude", precision: 9, scale: 6, null: false
    t.decimal "longitude", precision: 9, scale: 6, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["geonames_id"], name: "index_places_on_geonames_id", unique: true
    t.index ["names"], name: "index_places_on_names", using: :gin
    t.index ["normalized_name"], name: "index_places_on_normalized_name_trgm", opclass: :gin_trgm_ops, using: :gin
  end

  create_table "releases", force: :cascade do |t|
    t.bigint "film_id", null: false
    t.string "kind", null: false
    t.string "label"
    t.date "starts_on", null: false
    t.date "ends_on", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["film_id"], name: "index_releases_on_film_id"
  end

  create_table "scrape_runs", force: :cascade do |t|
    t.bigint "chain_id", null: false
    t.string "status", null: false
    t.datetime "started_at"
    t.datetime "finished_at"
    t.integer "showings_created", default: 0, null: false
    t.integer "showings_updated", default: 0, null: false
    t.integer "showings_skipped", default: 0, null: false
    t.text "error_message"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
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
    t.datetime "film_starts_at"
    t.boolean "premium_screen", default: false, null: false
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
    t.string "email"
    t.string "encrypted_password", default: "", null: false
    t.string "reset_password_token"
    t.datetime "reset_password_sent_at"
    t.datetime "remember_created_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.boolean "admin", default: false, null: false
    t.boolean "guest", default: false, null: false
    t.datetime "last_visited_at"
    t.index ["email"], name: "index_users_on_email", unique: true
    t.index ["reset_password_token"], name: "index_users_on_reset_password_token", unique: true
    t.check_constraint "guest OR email IS NOT NULL", name: "users_guest_or_email"
  end

  add_foreign_key "cinemas", "chains", on_delete: :cascade
  add_foreign_key "film_aliases", "chains", column: "source_chain_id", on_delete: :cascade
  add_foreign_key "film_aliases", "films", on_delete: :nullify
  add_foreign_key "film_candidates", "films"
  add_foreign_key "film_identifiers", "films", on_delete: :cascade
  add_foreign_key "releases", "films", on_delete: :cascade
  add_foreign_key "scrape_runs", "chains", on_delete: :cascade
  add_foreign_key "showings", "cinemas", on_delete: :cascade
  add_foreign_key "showings", "releases", on_delete: :cascade
  add_foreign_key "showings", "scrape_runs", on_delete: :nullify
  add_foreign_key "user_cinemas", "cinemas", on_delete: :cascade
  add_foreign_key "user_cinemas", "users", on_delete: :cascade
  add_foreign_key "user_films", "films", on_delete: :cascade
  add_foreign_key "user_films", "users", on_delete: :cascade
end
