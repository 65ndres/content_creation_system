require "test_helper"
require "minitest/mock"

class SceneImageReviewTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup do
    @scene = scenes(:one)
    @scene.update_columns(video_url: nil, video_gen_id: nil, leonardo_video_url: nil, image_reviews: [],
                          ai_image_prompt: [ "Mary holds the newborn Jesus in the manger." ], images_total: 1,
                          images_data: [ { "leonardo_image_gen_id" => "gen", "static_url" => "https://cdn.leonardo.ai/manger.jpg" } ])
  end

  BEARDED = { "ok" => false, "problems" => [ "The baby in the manger has a full beard." ],
              "fixed_prompt" => "Mary holds the newborn Jesus, who has a small round beardless baby face, in the manger." }.freeze

  test "images that pass go on to the scene video" do
    seen = nil
    reviewer = ->(scene, image_url:, prompt:) { seen = [ image_url, prompt ]; { "ok" => true, "problems" => [], "fixed_prompt" => "" } }

    assert_enqueued_with(job: GenerateSceneVideoJob, args: [ @scene ]) do
      ChatGPTClient.stub(:review_scene_image, reviewer) { SceneImageReview.perform(@scene) }
    end

    assert_equal [ "https://cdn.leonardo.ai/manger.jpg", "Mary holds the newborn Jesus in the manger." ], seen
    assert_equal "passed", @scene.reload.image_review_status
  end

  test "an image with a problem is redrawn from the corrected prompt instead of becoming video" do
    assert_no_enqueued_jobs only: GenerateSceneVideoJob do
      assert_enqueued_with(job: CreateSceneImagesJob) do
        ChatGPTClient.stub(:review_scene_image, BEARDED) { SceneImageReview.perform(@scene) }
      end
    end

    @scene.reload
    assert_equal [ BEARDED["fixed_prompt"] ], StoryJsonNormalizer.normalize_ai_image_prompts(@scene.ai_image_prompt)
    assert_empty @scene.images_data
    assert_equal "fixed", @scene.image_review_status
    assert_equal [ "The baby in the manger has a full beard." ], @scene.image_review_problems
  end

  test "after the last redraw the images are kept and the scene is flagged" do
    @scene.update_columns(image_reviews: (1..SceneImageReview::MAX_REDRAWS).map { |round|
      { "round" => round, "image_index" => 0, "ok" => false, "problems" => [ "bearded baby" ], "action" => "redrawn" }
    })

    assert_enqueued_with(job: GenerateSceneVideoJob, args: [ @scene ]) do
      assert_no_enqueued_jobs only: CreateSceneImagesJob do
        ChatGPTClient.stub(:review_scene_image, BEARDED) { SceneImageReview.perform(@scene) }
      end
    end

    assert_equal "flagged", @scene.reload.image_review_status
    assert_equal "https://cdn.leonardo.ai/manger.jpg", @scene.images_data.first["static_url"]
  end

  test "a review that can't run lets the images through" do
    failing = ->(*, **) { raise "OpenAI: You exceeded your current quota (insufficient_quota)" }

    assert_enqueued_with(job: GenerateSceneVideoJob, args: [ @scene ]) do
      ChatGPTClient.stub(:review_scene_image, failing) { SceneImageReview.perform(@scene) }
    end

    review = @scene.reload.image_reviews.last
    assert review["ok"]
    assert_match "insufficient_quota", review["skipped"]
  end

  test "IMAGE_REVIEW=off skips the review" do
    ENV["IMAGE_REVIEW"] = "off"
    assert_enqueued_with(job: GenerateSceneVideoJob, args: [ @scene ]) do
      ChatGPTClient.stub(:review_scene_image, ->(*, **) { flunk "reviewed" }) { SceneImageReview.perform(@scene) }
    end
  ensure
    ENV.delete("IMAGE_REVIEW")
  end

  test "regenerating a scene by hand starts a fresh round of reviews" do
    @scene.update_columns(image_reviews: [ { "round" => 1, "ok" => false, "action" => "kept" } ])
    @scene.regenerate_leonardo_generation!(prompt: "A new prompt.")

    assert_nil @scene.reload.image_review_status
  end
end
