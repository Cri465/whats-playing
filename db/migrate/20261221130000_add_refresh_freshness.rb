class AddRefreshFreshness < ActiveRecord::Migration[8.1]
  def change
    add_column :chains, :refresh_window_minutes, :integer, default: 60, null: false
    add_column :cinemas, :refresh_attempted_at, :datetime
  end
end
