class CreateScrapeRuns < ActiveRecord::Migration[8.1]
  def change
    create_table :scrape_runs do |t|
      t.references :chain, null: false, foreign_key: true
      t.string :status, null: false, default: "running"
      t.datetime :started_at
      t.datetime :finished_at
      t.integer :showings_created, null: false, default: 0
      t.integer :showings_updated, null: false, default: 0
      t.integer :showings_skipped, null: false, default: 0
      t.text :error_message

      t.timestamps
    end

    add_index :scrape_runs, [ :chain_id, :status, :started_at ]
  end
end
