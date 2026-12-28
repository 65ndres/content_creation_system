# A project's recurring characters for one art style (see CastMember), and the
# style a story type draws its characters from.
class CreateCastMembers < ActiveRecord::Migration[8.1]
  def change
    create_table :cast_members do |t|
      t.references :project, null: false, foreign_key: true
      t.string :style, null: false
      t.string :name, null: false
      t.jsonb :aliases, null: false, default: []
      t.text :look, null: false
      t.string :portrait_gen_id
      t.string :portrait_image_id
      t.string :portrait_url
      t.timestamps
    end
    add_index :cast_members, [ :project_id, :style, :name ], unique: true

    add_column :story_types, :cast_style, :string
  end
end
