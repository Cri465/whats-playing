class RemoveHomeLocationFromUsers < ActiveRecord::Migration[8.1]
  def change
    remove_column :users, :home_postcode, :string
    remove_column :users, :home_latitude, :decimal, precision: 9, scale: 6
    remove_column :users, :home_longitude, :decimal, precision: 9, scale: 6
    remove_column :users, :search_radius_miles, :integer, default: 10, null: false
  end
end
