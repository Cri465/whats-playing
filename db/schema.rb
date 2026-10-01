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

ActiveRecord::Schema[8.1].define(version: 2026_10_01_123510) do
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
end
