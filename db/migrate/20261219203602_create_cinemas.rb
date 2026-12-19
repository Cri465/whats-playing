class CreateCinemas < ActiveRecord::Migration[8.1]
  def change
    create_table :cinemas do |t|
      t.references :chain, null: false, foreign_key: { on_delete: :cascade }
      t.string :name, null: false
      t.string :site_slug
      t.string :address
      t.string :postcode
      t.decimal :latitude, precision: 9, scale: 6
      t.decimal :longitude, precision: 9, scale: 6
      t.boolean :active, null: false, default: true
      t.datetime :last_scraped_at

      t.timestamps
    end
    add_index :cinemas, %i[chain_id site_slug], unique: true
  end
end
