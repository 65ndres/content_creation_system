class StoryType < ApplicationRecord
  DEFAULT_VOICE_ID = "HIGUfNOdjuWQwwapnTRW"

  belongs_to :project
  belongs_to :outro_video, optional: true
  has_many :stories

  before_validation :assign_default_voice_id
  before_save :reset_visual_style, if: :reset_visual_style?

  validates :voice_id, presence: true
  validate :outro_video_in_same_project
  after_save { @visual_style_assigned = false }

  def visual_style=(value)
    @visual_style_assigned = true
    super
  end

  # Captions-only story types (render_settings "karaoke") show the narration as
  # karaoke captions on a brand background: no characters, images or AI video.
  def karaoke?
    ActiveModel::Type::Boolean.new.cast(render_settings.to_h.stringify_keys["karaoke"]) || false
  end

  # Karaoke story types with render_settings "verse_teaching" build their script and
  # scenes from a Serenity verse of the day (VerseTeachingScript) instead of ChatGPT:
  # the verse, then its teaching, in one video.
  def verse_teaching?
    karaoke? && (ActiveModel::Type::Boolean.new.cast(render_settings.to_h.stringify_keys["verse_teaching"]) || false)
  end

  # The art style every image of this story type must share (character seed
  # included). Extracted once from scenes_json_prompts when it was never set.
  def seed_visual_style
    return visual_style if visual_style.present?

    extracted = ChatGPTClient.extract_visual_style(scenes_json_prompts)
    if extracted.present?
      update_column(:visual_style, extracted) if persisted?
      self[:visual_style] = extracted
    end
    visual_style.presence || name.to_s.strip
  end

  private

  def outro_video_in_same_project
    return if outro_video.nil? || outro_video.project_id == project_id

    errors.add(:outro_video, "must belong to the same project")
  end

  def assign_default_voice_id
    self.voice_id = voice_id.to_s.strip
    self.voice_id = DEFAULT_VOICE_ID if voice_id.blank?
  end

  # A new scenes prompt can describe a new style, so the extracted one is stale.
  # A style passed in the same save is kept, even when it is unchanged.
  def reset_visual_style?
    persisted? && scenes_json_prompts_changed? && !@visual_style_assigned
  end

  def reset_visual_style
    self.visual_style = nil
  end
end
