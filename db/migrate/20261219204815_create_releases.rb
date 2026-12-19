class CreateReleases < ActiveRecord::Migration[8.1]
  def change
    create_table :releases do |t|
      t.references :film, null: false, foreign_key: { on_delete: :cascade }
      t.string :kind, null: false
      t.string :label
      t.date :starts_on, null: false
      t.date :ends_on, null: false

      t.timestamps
    end
  end
end
