# Style example images (Leonardo uploaded init image ids) that go with every
# Nano Banana 2 picture of a story type, so a look the prompt alone can't
# describe (the ink comic style) comes out the same in every scene.
class AddStyleReferenceIdsToStoryTypes < ActiveRecord::Migration[8.1]
  def change
    add_column :story_types, :style_reference_ids, :jsonb, null: false, default: []
  end
end
