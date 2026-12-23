class AddPremiumScreenToShowings < ActiveRecord::Migration[8.1]
  def change
    add_column :showings, :premium_screen, :boolean, default: false, null: false
  end
end
