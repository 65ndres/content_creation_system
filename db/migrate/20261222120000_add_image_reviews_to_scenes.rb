# Each review of a scene's images (see SceneImageReview): when it ran, what it
# found, and whether the images were regenerated or kept.
class AddImageReviewsToScenes < ActiveRecord::Migration[8.1]
  def change
    add_column :scenes, :image_reviews, :jsonb, default: [], null: false
  end
end
