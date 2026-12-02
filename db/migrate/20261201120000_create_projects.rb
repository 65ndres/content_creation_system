# Splits the studio by project (Tiny Rest, Promesas). Story types, sources and
# outro videos belong to a project; stories follow their story type.
#
# Existing rows are assigned here:
#   * story types named "Tiny Rest…" → Tiny Rest, every other one → Promesas
#   * the old generic types nobody uses (Comic News, Real Events Documentary,
#     Government Outreach, Dark Fact) are deleted when no story uses them
#   * sources and outro videos follow the story types that use them; unused
#     ones go to Promesas
class CreateProjects < ActiveRecord::Migration[8.1]
  RETIRED_STORY_TYPES = [ "Comic News", "Real Events Documentary", "Government Outreach", "Dark Fact" ].freeze

  def up
    create_table :projects do |t|
      t.string :name, null: false
      t.string :slug, null: false
      t.references :default_story_type, foreign_key: { to_table: :story_types, on_delete: :nullify }
      t.string :default_image_generation_model
      t.string :default_video_generation_model
      t.boolean :default_auto_produce, default: true, null: false
      t.string :default_voice_id
      t.references :default_outro_video, foreign_key: { to_table: :outro_videos, on_delete: :nullify }
      t.text :caption_style
      t.timestamps
    end
    add_index :projects, :slug, unique: true

    add_reference :story_types, :project, foreign_key: true
    add_reference :sources, :project, foreign_key: true
    add_reference :outro_videos, :project, foreign_key: true

    execute <<~SQL
      INSERT INTO projects (name, slug, created_at, updated_at) VALUES
        ('Tiny Rest', 'tiny-rest', NOW(), NOW()),
        ('Promesas', 'promesas', NOW(), NOW());
    SQL

    retired = RETIRED_STORY_TYPES.map { |name| connection.quote(name) }.join(", ")
    execute <<~SQL
      DELETE FROM story_types st
      WHERE st.name IN (#{retired})
        AND NOT EXISTS (SELECT 1 FROM stories s WHERE s.story_type_id = st.id);
    SQL

    execute <<~SQL
      UPDATE story_types SET project_id = (
        SELECT id FROM projects
        WHERE slug = CASE WHEN story_types.name ILIKE 'tiny rest%' THEN 'tiny-rest' ELSE 'promesas' END
      );
    SQL

    # A source used by both projects (none today) goes to the one that used it most.
    execute <<~SQL
      UPDATE sources SET project_id = picked.project_id
      FROM (
        SELECT DISTINCT ON (s.source_id) s.source_id, st.project_id
        FROM stories s JOIN story_types st ON st.id = s.story_type_id
        GROUP BY s.source_id, st.project_id
        ORDER BY s.source_id, COUNT(*) DESC, st.project_id
      ) picked
      WHERE sources.id = picked.source_id;
    SQL

    execute <<~SQL
      UPDATE outro_videos SET project_id = picked.project_id
      FROM (
        SELECT DISTINCT ON (outro_video_id) outro_video_id, project_id
        FROM story_types WHERE outro_video_id IS NOT NULL
        GROUP BY outro_video_id, project_id
        ORDER BY outro_video_id, COUNT(*) DESC, project_id
      ) picked
      WHERE outro_videos.id = picked.outro_video_id;
    SQL

    execute <<~SQL
      UPDATE sources SET project_id = (SELECT id FROM projects WHERE slug = 'promesas') WHERE project_id IS NULL;
      UPDATE outro_videos SET project_id = (SELECT id FROM projects WHERE slug = 'promesas') WHERE project_id IS NULL;
    SQL

    change_column_null :story_types, :project_id, false
    change_column_null :sources, :project_id, false
    change_column_null :outro_videos, :project_id, false
  end

  # Deleted story types are not restored.
  def down
    remove_reference :outro_videos, :project, foreign_key: true
    remove_reference :sources, :project, foreign_key: true
    remove_reference :story_types, :project, foreign_key: true
    drop_table :projects
  end
end
