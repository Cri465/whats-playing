class ScopeFilmTitleUniquenessToUnverified < ActiveRecord::Migration[8.1]
  def change
    reversible do |dir|
      dir.up do
        remove_index :films, name: "index_films_on_normalized_title_and_year"
        remove_index :films, name: "index_films_on_normalized_title_without_year"
      end
      dir.down do
        add_index :films, [ :normalized_title, :year ], unique: true, name: "index_films_on_normalized_title_and_year"
        add_index :films, :normalized_title, unique: true, where: "year IS NULL", name: "index_films_on_normalized_title_without_year"
      end
    end

    add_index :films, [ :normalized_title, :year ], unique: true, where: "tmdb_id IS NULL", name: "index_films_on_normalized_title_and_year"
    add_index :films, :normalized_title, unique: true, where: "year IS NULL AND tmdb_id IS NULL", name: "index_films_on_normalized_title_without_year"
  end
end
