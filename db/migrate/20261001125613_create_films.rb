class CreateFilms < ActiveRecord::Migration[8.1]
  def change
    create_table :films do |t|
      t.string :title, null: false
      t.string :normalized_title, null: false
      t.integer :year
      t.integer :runtime_minutes
      t.string :certificate
      t.integer :tmdb_id
      t.text :synopsis

      t.timestamps
    end

    # NULLs are distinct in Postgres unique indexes, so films with an unknown
    # year need the partial index below to stay deduplicated.
    add_index :films, [ :normalized_title, :year ], unique: true, where: "year IS NOT NULL"
    add_index :films, :normalized_title, unique: true, where: "year IS NULL"
    add_index :films, :tmdb_id, unique: true, where: "tmdb_id IS NOT NULL"
    add_index :films, :normalized_title, using: :gin, opclass: :gin_trgm_ops,
              name: "index_films_on_normalized_title_trgm"
  end
end
