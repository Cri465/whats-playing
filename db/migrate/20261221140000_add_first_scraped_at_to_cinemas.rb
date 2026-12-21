class AddFirstScrapedAtToCinemas < ActiveRecord::Migration[8.1]
  def up
    add_column :cinemas, :first_scraped_at, :datetime

    # Every showing that exists now came from imports before the schedule, so
    # none of them is publish signal: treat them all as first import.
    execute "UPDATE cinemas SET first_scraped_at = last_scraped_at"
  end

  def down
    remove_column :cinemas, :first_scraped_at
  end
end
