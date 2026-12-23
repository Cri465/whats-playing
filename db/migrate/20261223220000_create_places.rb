class CreatePlaces < ActiveRecord::Migration[8.1]
  def change
    create_table :places do |t|
      t.integer :geonames_id, null: false, index: { unique: true }
      t.string :name, null: false
      t.string :normalized_name, null: false
      t.string :names, array: true, null: false, default: []
      t.string :area
      t.string :nation, null: false
      t.bigint :population, null: false, default: 0
      t.decimal :latitude, precision: 9, scale: 6, null: false
      t.decimal :longitude, precision: 9, scale: 6, null: false
      t.timestamps

      t.index :names, using: :gin
      t.index :normalized_name, using: :gin, opclass: :gin_trgm_ops, name: "index_places_on_normalized_name_trgm"
    end
  end
end
