class CreateFilmCandidates < ActiveRecord::Migration[8.1]
  def change
    create_table :film_candidates do |t|
      t.references :film, null: false, foreign_key: true
      t.string :tmdb_id, null: false
      t.string :title, null: false
      t.integer :year
      t.integer :runtime_minutes
      t.string :poster_path
      t.string :status, null: false, default: "pending"
      t.timestamps
    end
    add_index :film_candidates, [ :film_id, :tmdb_id ], unique: true
  end
end
