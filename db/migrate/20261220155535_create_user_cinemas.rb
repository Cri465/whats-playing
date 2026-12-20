class CreateUserCinemas < ActiveRecord::Migration[8.1]
  def change
    create_table :user_cinemas do |t|
      t.references :user, null: false, foreign_key: { on_delete: :cascade }
      t.references :cinema, null: false, foreign_key: { on_delete: :cascade }
      t.boolean :favourite, null: false, default: false
      t.boolean :muted, null: false, default: false

      t.timestamps
    end

    add_index :user_cinemas, [ :user_id, :cinema_id ], unique: true
  end
end
