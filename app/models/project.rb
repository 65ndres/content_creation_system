# A brand the studio makes videos for (Tiny Rest, Promesas). Story types,
# sources and outro videos belong to one project; stories follow their story
# type. The default_* settings prefill the New story and New story type forms.
class Project < ApplicationRecord
  has_many :story_types, dependent: :restrict_with_error
  has_many :stories, through: :story_types
  has_many :sources, dependent: :restrict_with_error
  has_many :outro_videos, dependent: :restrict_with_error
  has_many :social_accounts, dependent: :destroy
  has_many :cast_members, dependent: :destroy

  belongs_to :default_story_type, class_name: "StoryType", optional: true
  belongs_to :default_outro_video, class_name: "OutroVideo", optional: true

  before_validation :assign_slug, :normalize_defaults

  validates :name, presence: true, uniqueness: { case_sensitive: false }
  validates :slug, presence: true, uniqueness: true, format: { with: /\A[a-z0-9]+(?:-[a-z0-9]+)*\z/ }
  validates :accent_color, format: { with: /\A#\h{6}\z/, message: "must be a hex color like #c9a24a" }, allow_nil: true
  validate :defaults_belong_to_project

  DEFAULT_ACCENT = "#c9a24a".freeze

  # Hex color for the project's dot and page line; validated, so safe in a style attribute.
  def accent
    accent_color.presence || DEFAULT_ACCENT
  end

  def to_param
    slug
  end

  # Settings for a story started in this project, before the form overrides them.
  def new_story
    Story.new(
      story_type_id: default_story_type_id,
      image_generation_model: default_image_generation_model.presence || LeonardoClient::DEFAULT_IMAGE_MODEL,
      video_generation_model: default_video_generation_model,
      auto_produce: default_auto_produce
    )
  end

  private

  def assign_slug
    self.slug = name.to_s.parameterize if slug.blank?
  end

  def normalize_defaults
    self.default_image_generation_model = default_image_generation_model.presence
    self.default_video_generation_model = default_video_generation_model.presence
    self.default_voice_id = default_voice_id.to_s.strip.presence
    self.caption_style = caption_style.to_s.strip.presence
    self.accent_color = accent_color.to_s.strip.downcase.presence
  end

  def defaults_belong_to_project
    if default_story_type && default_story_type.project_id != id
      errors.add(:default_story_type, "must be one of this project's story types")
    end
    if default_outro_video && default_outro_video.project_id != id
      errors.add(:default_outro_video, "must be one of this project's outro videos")
    end
  end
end
