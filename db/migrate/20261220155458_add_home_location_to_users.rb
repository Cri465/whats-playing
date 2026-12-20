class AddHomeLocationToUsers < ActiveRecord::Migration[8.1]
  def change
    add_column :users, :home_postcode, :string
    add_column :users, :home_latitude, :decimal, precision: 9, scale: 6
    add_column :users, :home_longitude, :decimal, precision: 9, scale: 6
    add_column :users, :search_radius_miles, :integer, null: false, default: 10
  end
end
