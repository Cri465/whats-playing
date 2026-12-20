class AddFilmStartsAtToShowings < ActiveRecord::Migration[8.1]
  def change
    add_column :showings, :film_starts_at, :datetime
  end
end
