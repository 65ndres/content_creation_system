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

  # A verse + teaching type with render_settings "cards" makes the short card
  # video instead of karaoke: the verse card, then the teaching card, each on
  # screen for card_seconds with every word lit, over a slice of the music file
  # (render_settings "music", a path under the app) instead of a narrator.
  DEFAULT_CARD_SECONDS = 5
  DEFAULT_CARD_MUSIC = "storage/music/verse-cards.mp3"

  def verse_cards?
    verse_teaching? && (ActiveModel::Type::Boolean.new.cast(render_settings.to_h.stringify_keys["cards"]) || false)
  end

  def card_seconds
    seconds = render_settings.to_h.stringify_keys["card_seconds"].to_f
    seconds.positive? ? seconds : DEFAULT_CARD_SECONDS
  end

  def card_music_path
    Rails.root.join(render_settings.to_h.stringify_keys["music"].presence || DEFAULT_CARD_MUSIC).to_s
  end

  # The project's shared recurring characters this type draws from (see
  # CastMember), when cast_style is set: "anime" types share one Peter.
  def cast_members
    return CastMember.none if cast_style.blank?

    project.cast_members.styled(cast_style)
  end

  # This type's own cast, then the shared cast members the text mentions (all of
  # them without text). The shared description wins over the type's own.
  def full_cast(text = nil)
    shared = cast_members.to_a
    shared = shared.select { |member| member.mentioned_in?(text) } if text
    own = StoryJsonNormalizer.normalize_characters(cast)
    own = StoryJsonNormalizer.filter_characters_in_text(own, text.to_s) if text
    shared_names = shared.map { |member| member.name.downcase }
    own.reject { |character| shared_names.include?(character["name"].to_s.downcase) } + shared.map(&:to_character)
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
