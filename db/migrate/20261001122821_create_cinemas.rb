class CreateCinemas < ActiveRecord::Migration[8.1]
  def change
    create_table :cinemas do |t|
      t.references :chain, null: false, foreign_key: true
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

    # Partial index: a venue discovered without a scraper mapping has a NULL
    # site_slug, and many such venues may coexist in one chain.
    add_index :cinemas, [ :chain_id, :site_slug ], unique: true,
              where: "site_slug IS NOT NULL"
    add_index :cinemas, [ :latitude, :longitude ]
  end
end
