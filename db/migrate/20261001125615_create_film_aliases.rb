class CreateFilmAliases < ActiveRecord::Migration[8.1]
  def change
    create_table :film_aliases do |t|
      t.references :film, foreign_key: true
      t.references :source_chain, foreign_key: { to_table: :chains }
      t.string :raw_title, null: false
      t.decimal :confidence, precision: 4, scale: 3, null: false, default: 0.0

      t.timestamps
    end

    add_index :film_aliases, [ :raw_title, :source_chain_id ], unique: true,
              where: "source_chain_id IS NOT NULL"
    add_index :film_aliases, :raw_title, unique: true, where: "source_chain_id IS NULL"
  end
end
