class Scene < ApplicationRecord
  has_one_attached :audio
  belongs_to :story

  # Audio is enqueued by Story#create_scenes once every scene exists, so each
  # narration request can see its neighbours' text (see ElevenlabsClient).

  def create_audio
    CreateSceneAudioJob.perform_later(self)
  end

  def create_video_and_audio
    create_audio
  end

  def merged?
    merged_audio_video_url.present?
  end

  # A captions-only scene needs no picture: the video editor draws its background.
  def video_ready?
    captions_only? || leonardo_video_url.present? || video_url.present?
  end

  def captions_only?
    story.story_type.karaoke?
  end

  def leonardo_generation_in_flight?
    if story.leonardo_direct_video?
      (leonardo_video_gen_id.present? || start_frame_gen_id.present?) && !video_ready?
    else
      Array(images_data).any? { |image_data| image_data["leonardo_image_gen_id"].present? } && !video_ready?
    end
  end

  def apply_prompt_text!(text)
    stripped = text.to_s.strip
    return if stripped.blank?

    prompts = if story.leonardo_direct_video?
      [ stripped ]
    else
      StoryJsonNormalizer.normalize_ai_image_prompts(
        stripped.split(/\n\s*\n/).map(&:strip).reject(&:blank?)
      )
    end
    return if prompts.blank?

    self.ai_image_prompt = prompts
    self.images_total = prompts.size
  end

  def reset_visual_generation!
    self.leonardo_video_url = nil
    self.leonardo_video_gen_id = nil
    self.video_url = nil
    self.video_gen_id = nil
    self.images_data = []
    self.merged_audio_video_url = nil
    self.merged_audio_video_gen_id = nil
    # A new prompt needs a new first frame (a brand end card keeps its uploaded one).
    unless start_frame_image_type == "UPLOADED"
      self.start_frame_gen_id = nil
      self.start_frame_image_id = nil
      self.start_frame_image_type = nil
    end
  end

  # A redraw someone asks for starts a fresh round of image reviews; a redraw
  # the review itself asks for keeps counting (see SceneImageReview).
  def regenerate_leonardo_generation!(prompt: nil, keep_reviews: false)
    apply_prompt_text!(prompt)
    reset_visual_generation!
    self.image_reviews = [] unless keep_reviews
    save!
    clear_story_video!
    enqueue_leonardo_generation!
  end

  def regenerate_audio!(text: nil)
    self.text = text.to_s.strip unless text.nil?
    return false if self.text.blank?

    audio.purge if audio.attached?
    self.merged_audio_video_url = nil
    self.merged_audio_video_gen_id = nil
    assign_audio_too_long(false)
    save!
    clear_story_video!
    CreateSceneAudioJob.perform_later(self)
    true
  end

  def rebuild_slideshow_video!
    return false unless has_generated_stills?
    return false unless audio.attached?

    self.video_url = nil
    self.video_gen_id = nil
    self.merged_audio_video_url = nil
    self.merged_audio_video_gen_id = nil
    save!
    clear_story_video!
    GenerateSceneVideoJob.perform_later(self)
    true
  end

  def enqueue_leonardo_generation!(wait: 0)
    return false if video_ready? || leonardo_generation_in_flight?

    job = story.leonardo_direct_video? ? LeonardoCreateSceneVideoJob : CreateSceneImagesJob
    if wait.to_f.positive?
      job.set(wait: wait).perform_later(self)
    else
      job.perform_later(self)
    end
    true
  end

  # What the image review made of this scene's current images: nil before any
  # review, "passed", "fixed" (passed after a redraw) or "flagged" (problems
  # remained after the last redraw, the images were kept anyway).
  def image_review_status
    return if image_reviews.blank?
    return "flagged" if image_reviews.any? { |review| review["action"] == "kept" }

    image_reviews.any? { |review| review["action"] == "redrawn" } ? "fixed" : "passed"
  end

  # The problems the review found, newest round first.
  def image_review_problems
    image_reviews.reject { |review| review["ok"] }.sort_by { |review| -review["round"].to_i }
                 .flat_map { |review| Array(review["problems"]) }.uniq
  end

  def generation_status_label
    return "Complete" if merged?
    return "Generating" if leonardo_generation_in_flight? || video_ready?
    "Waiting"
  end

  def leonardo_scene_video_generation_completed?
    story.scenes.reduce(true) do |is_completed, scene|
      is_completed && scene.leonardo_video_url.present?
    end
  end

  def images_generation_completed?
    return false if images_data.blank?

    images_data.all? { |image_data| image_data["static_url"].present? }
  end

  def has_generated_stills?
    images_data.any? { |image_data| image_data["static_url"].present? }
  end

  # The scene's first drawn picture (a post's cover can be any scene's).
  def still_url
    Array(images_data).filter_map { |image_data| image_data.is_a?(Hash) ? image_data["static_url"].presence : nil }.first
  end

  def assign_audio_too_long(value)
    self.class.refresh_audio_too_long_column!
    return unless has_attribute?(:audio_too_long)

    self.audio_too_long = value
  end

  def self.refresh_audio_too_long_column!
    return if column_names.include?("audio_too_long")

    reset_column_information
  end

  private

  def clear_story_video!
    return unless story.video_url.present? || story.video_gen_id.present?

    story.update_columns(video_url: nil, video_gen_id: nil)
  end
end
