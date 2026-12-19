class CreateFilmAliases < ActiveRecord::Migration[8.1]
  def change
    create_table :film_aliases do |t|
      t.string :raw_title, null: false
      t.references :source_chain, foreign_key: { to_table: :chains, on_delete: :cascade }
      t.references :film, foreign_key: { on_delete: :nullify }
      t.float :confidence, null: false, default: 0

      t.timestamps
    end
    add_index :film_aliases, %i[source_chain_id raw_title], unique: true
    # Null chains never collide in the index above, so chainless aliases get their own.
    add_index :film_aliases, :raw_title, unique: true, where: "source_chain_id IS NULL",
              name: "index_film_aliases_on_raw_title_without_chain"
  end
end
