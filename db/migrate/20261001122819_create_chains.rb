class CreateChains < ActiveRecord::Migration[8.1]
  def change
    create_table :chains do |t|
      t.string :name, null: false
      t.string :slug, null: false
      t.string :scraper_key, null: false
      t.string :base_url, null: false
      t.boolean :active, null: false, default: true
      t.integer :refresh_interval_hours, null: false, default: 24
      t.datetime :robots_checked_at

      t.timestamps
    end

    add_index :chains, :slug, unique: true
  end
end
