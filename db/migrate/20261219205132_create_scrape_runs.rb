class CreateScrapeRuns < ActiveRecord::Migration[8.1]
  def change
    create_table :scrape_runs do |t|
      t.references :chain, null: false, foreign_key: { on_delete: :cascade }
      t.string :status, null: false
      t.datetime :started_at
      t.datetime :finished_at
      t.integer :showings_created, null: false, default: 0
      t.integer :showings_updated, null: false, default: 0
      t.integer :showings_skipped, null: false, default: 0
      t.text :error_message

      t.timestamps
    end
  end
end
