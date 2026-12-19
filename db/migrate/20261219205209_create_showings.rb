class CreateShowings < ActiveRecord::Migration[8.1]
  def change
    create_table :showings do |t|
      t.references :release, null: false, foreign_key: { on_delete: :cascade }
      t.references :cinema, null: false, foreign_key: { on_delete: :cascade }
      t.references :scrape_run, foreign_key: { on_delete: :nullify }
      t.datetime :starts_at, null: false
      t.string :screen_name, null: false, default: ""
      t.string :formats, array: true, null: false, default: []
      t.string :booking_url
      t.string :external_id
      t.datetime :withdrawn_at

      t.timestamps
    end
    add_index :showings, %i[cinema_id release_id starts_at screen_name], unique: true, name: "index_showings_uniqueness"
    add_index :showings, %i[cinema_id starts_at]
  end
end
