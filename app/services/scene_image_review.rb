# A second look at every scene image before it goes into the video. A vision
# model compares each image with the scene's narration, its prompt, the story's
# characters and the art style (see ChatGPTClient.review_scene_image), to catch
# what image models get wrong: a bearded baby Jesus, an old priest drawn young,
# extra fingers, stray text.
#
# A scene whose images pass goes on to its video. One that fails is drawn again
# from a corrected prompt, up to MAX_REDRAWS times; after that its images are
# kept so the story still finishes, and the story page flags the scene.
# Every review is logged on the scene (image_reviews). A review that can't run
# (OpenAI down, out of credits) lets the images through.
# Set IMAGE_REVIEW=off to skip reviews.
class SceneImageReview
  MAX_REDRAWS = 2

  def self.enabled?
    ENV["IMAGE_REVIEW"].to_s.downcase != "off"
  end

  def self.perform(scene)
    new(scene).perform
  end

  def initialize(scene)
    @scene = scene
  end

  def perform
    images = scene.images_data.select { |image| image["static_url"].present? }
    return continue_to_video if !self.class.enabled? || images.empty?

    prompts = StoryJsonNormalizer.normalize_ai_image_prompts(scene.ai_image_prompt)
    round = scene.image_reviews.map { |review| review["round"].to_i }.max.to_i + 1
    reviews = scene.images_data.each_with_index.filter_map do |image, i|
      next if image["static_url"].blank?

      review(image["static_url"], prompts[i] || prompts.last, round, i)
    end
    failed = reviews.reject { |review| review["ok"] }

    if failed.empty?
      record(reviews)
      continue_to_video
    elsif round <= MAX_REDRAWS
      fixed = prompts.each_with_index.map do |prompt, i|
        failure = failed.find { |review| review["image_index"] == i }
        failure ? corrected_prompt(prompt, failure) : prompt
      end
      record(reviews.map { |review| review["ok"] ? review : review.merge("action" => "redrawn") })
      Rails.logger.warn("SceneImageReview scene=#{scene.id} round=#{round}: redrawing, #{failed.flat_map { |r| r['problems'] }.join('; ')}")
      scene.regenerate_leonardo_generation!(prompt: fixed.join("\n\n"), keep_reviews: true)
    else
      record(reviews.map { |review| review["ok"] ? review : review.merge("action" => "kept") })
      Rails.logger.warn("SceneImageReview scene=#{scene.id}: still has problems after #{MAX_REDRAWS} redraws, keeping the images")
      continue_to_video
    end
  end

  private

  attr_reader :scene

  def review(image_url, prompt, round, index)
    entry = { "round" => round, "image_index" => index, "image_url" => image_url, "reviewed_at" => Time.current.iso8601 }
    verdict = ChatGPTClient.review_scene_image(scene, image_url: image_url, prompt: prompt)
    entry.merge(verdict.slice("ok", "problems", "notes"), "fixed_prompt" => verdict["fixed_prompt"].presence).compact
  rescue StandardError => e
    Rails.logger.error("SceneImageReview scene=#{scene.id}: review failed, letting the image through (#{e.message})")
    entry.merge("ok" => true, "skipped" => e.message.truncate(200))
  end

  def record(reviews)
    scene.image_reviews = scene.image_reviews + reviews
    scene.save!
  end

  # One prompt per image, with no blank lines: Scene#apply_prompt_text! splits on them.
  def corrected_prompt(prompt, failure)
    text = failure["fixed_prompt"].presence ||
           "#{prompt} Make sure of this: #{Array(failure['problems']).map { |p| "avoid #{p}" }.join('; ')}."
    text.to_s.gsub(/\s*\n\s*/, " ").strip
  end

  def continue_to_video
    return if scene.video_url.present? || scene.video_gen_id.present?

    GenerateSceneVideoJob.perform_later(scene)
  end
end
