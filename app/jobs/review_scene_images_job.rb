# Runs once a scene's images are done, before they become the scene's video.
class ReviewSceneImagesJob < ApplicationJob
  queue_as :default

  def perform(scene)
    Rails.logger.info("ReviewSceneImagesJob scene=#{scene.id}")
    SceneImageReview.perform(scene)
  end
end
