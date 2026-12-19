class CreateFilms < ActiveRecord::Migration[8.1]
  def change
    create_table :films do |t|
      t.string :title, null: false
      t.string :normalized_title, null: false
      t.integer :year
      t.integer :runtime_minutes
      t.string :certificate
      t.string :tmdb_id
      t.text :synopsis

      t.timestamps
    end
    add_index :films, %i[normalized_title year], unique: true
    # Null years never collide in the index above, so films without one get their own.
    add_index :films, :normalized_title, unique: true, where: "year IS NULL", name: "index_films_on_normalized_title_without_year"
    add_index :films, :tmdb_id, unique: true
    add_index :films, :normalized_title, using: :gin, opclass: :gin_trgm_ops, name: "index_films_on_normalized_title_trgm"
  end
end
