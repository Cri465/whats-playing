class AddTmdbCheckedAtToFilms < ActiveRecord::Migration[8.1]
  def change
    add_column :films, :tmdb_checked_at, :datetime
  end
end
