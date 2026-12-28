# The scene whose picture is the post's cover (Facebook thumbnail, Instagram
# Reels cover, TikTok cover frame). Empty means the story's first scene.
class AddCoverSceneToPosts < ActiveRecord::Migration[8.1]
  def change
    add_reference :posts, :cover_scene, foreign_key: { to_table: :scenes, on_delete: :nullify }
  end
end
