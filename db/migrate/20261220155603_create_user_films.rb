class CreateUserFilms < ActiveRecord::Migration[8.1]
  def change
    create_table :user_films do |t|
      t.references :user, null: false, foreign_key: { on_delete: :cascade }
      t.references :film, null: false, foreign_key: { on_delete: :cascade }

      t.timestamps
    end

    add_index :user_films, [ :user_id, :film_id ], unique: true
  end
end
