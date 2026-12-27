class AddGuestsToUsers < ActiveRecord::Migration[8.1]
  def change
    add_column :users, :guest, :boolean, null: false, default: false
    add_column :users, :last_visited_at, :datetime
    change_column_default :users, :email, from: "", to: nil
    change_column_null :users, :email, true
    add_check_constraint :users, "guest OR email IS NOT NULL", name: "users_guest_or_email"

    # Undone first: guests have no email, which the old column needs.
    reversible do |dir|
      dir.down { execute "DELETE FROM users WHERE guest" }
    end
  end
end
