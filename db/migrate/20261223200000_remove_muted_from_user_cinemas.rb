class RemoveMutedFromUserCinemas < ActiveRecord::Migration[8.1]
  # A muted follow would otherwise come back as an ordinary one.
  def up
    execute "DELETE FROM user_cinemas WHERE muted"
    remove_column :user_cinemas, :muted
  end

  def down
    add_column :user_cinemas, :muted, :boolean, default: false, null: false
  end
end
