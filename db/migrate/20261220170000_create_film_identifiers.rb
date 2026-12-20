class CreateFilmIdentifiers < ActiveRecord::Migration[8.1]
  def change
    create_table :film_identifiers do |t|
      t.references :film, null: false, foreign_key: { on_delete: :cascade }
      t.string :scheme, null: false
      t.string :value, null: false

      t.timestamps
    end
    add_index :film_identifiers, %i[scheme value], unique: true
  end
end
