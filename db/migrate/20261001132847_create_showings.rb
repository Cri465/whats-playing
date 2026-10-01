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
