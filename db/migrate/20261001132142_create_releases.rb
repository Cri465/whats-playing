class CreateReleases < ActiveRecord::Migration[8.1]
  def change
    create_table :releases do |t|
      t.references :film, null: false, foreign_key: true
      t.string :kind, null: false
      t.string :label
      t.date :starts_on, null: false
      t.date :ends_on, null: false

      t.timestamps
    end

    # The resolver's lookup: all engagements of one kind for one film, by date.
    add_index :releases, [ :film_id, :kind, :starts_on ]
    add_index :releases, [ :kind, :ends_on ]
  end
end
