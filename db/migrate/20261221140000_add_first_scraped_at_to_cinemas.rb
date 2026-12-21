class AddFirstScrapedAtToCinemas < ActiveRecord::Migration[8.1]
  def up
    add_column :cinemas, :first_scraped_at, :datetime

    execute <<~SQL.squish
      UPDATE cinemas SET first_scraped_at = COALESCE(
        (SELECT MIN(showings.created_at) FROM showings WHERE showings.cinema_id = cinemas.id),
        cinemas.last_scraped_at
      )
    SQL
  end

  def down
    remove_column :cinemas, :first_scraped_at
  end
end
