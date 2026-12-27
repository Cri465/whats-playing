class AddPosterUrlToFilmAliases < ActiveRecord::Migration[8.1]
  def change
    add_column :film_aliases, :poster_url, :string
  end
end
