class AddListingsUrlToCinemas < ActiveRecord::Migration[8.1]
  def change
    add_column :cinemas, :listings_url, :string
  end
end
