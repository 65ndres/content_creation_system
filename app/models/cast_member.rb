# A recurring character of a project, drawn in one art style (style "anime"):
# Jesus, Peter, the Virgin Mary... Story types whose cast_style matches share
# them, so Peter looks the same in a Gospel video and in The Twelve.
#
# look is the fixed description (age, face, hair, beard, clothes). The portrait
# is a base image drawn once from it (GenerateCastPortraitJob); whenever a scene
# prompt names the character, the portrait goes to the image model as a
# reference (LeonardoClient.scene_cast_references) and to the image review.
#
# aliases are other names stories use ("Simon Peter", "Cephas"). An alias two
# members share ("John", "Mary") only picks characters for a story; it never
# attaches a portrait, since it could mean either.
class CastMember < ApplicationRecord
  belongs_to :project

  normalizes :name, :style, with: ->(value) { value.to_s.strip }
  validates :name, :style, :look, presence: true
  validates :name, uniqueness: { scope: [ :project_id, :style ], case_sensitive: false }

  scope :styled, ->(style) { where(style: style.to_s).order(:id) }

  def aliases=(value)
    list = value.is_a?(String) ? value.split(",") : Array(value)
    super(list.map { |name| name.to_s.strip }.reject(&:blank?).uniq)
  end

  # Every name a story might call this character by.
  def names
    [ name, *aliases ].uniq { |n| n.downcase }
  end

  def portrait?
    portrait_image_id.present? && portrait_url.present?
  end

  def portrait_pending?
    portrait_gen_id.present? && !portrait?
  end

  def mentioned_in?(text)
    names.any? { |n| self.class.name_pattern(n).match?(text.to_s) }
  end

  # The cast entry Story#characters and the scene prompts use.
  def to_character
    { "name" => name, "physical_description" => look }
  end

  # Draws (or redraws) the base portrait. The old one stays until the new one is ready.
  def generate_portrait!
    update!(portrait_gen_id: nil)
    GenerateCastPortraitJob.perform_later(self)
  end

  # The art style text of the story types that use this cast.
  def style_text
    style_story_type&.seed_visual_style.to_s
  end

  # The style example images of the story types that use this cast (see
  # StoryType#style_reference_ids): the portrait is drawn with them too.
  def style_reference_ids
    Array(style_story_type&.style_reference_ids)
  end

  def style_story_type
    project.story_types.where(cast_style: style).order(:id).first
  end

  def self.name_pattern(name)
    /(?<![\p{L}\p{N}])#{Regexp.escape(name.to_s.strip)}(?![\p{L}\p{N}])/i
  end

  # The cast members a scene prompt names, in the order they first appear. A
  # name or alias that belongs to two members is skipped, and so is the adult
  # Jesus when the prompt shows him as a baby or child (the adult portrait would
  # give the baby a beard).
  def self.named_in(text, members)
    text = text.to_s
    counts = Hash.new(0)
    members.each { |member| member.names.each { |n| counts[n.downcase] += 1 } }

    found = members.filter_map do |member|
      next if member.name.casecmp?("Jesus") && young_jesus?(text)

      positions = member.names.select { |n| counts[n.downcase] == 1 }
                        .filter_map { |n| name_pattern(n).match(text)&.begin(0) }
      [ positions.min, member ] if positions.any?
    end
    found.sort_by(&:first).map(&:last)
  end

  YOUNG_JESUS = /(?:bab(?:y|e)|infant|newborn|child|boy|toddler|young)\s+(?:named\s+)?Jesus|Jesus\s*(?:,\s*)?(?:as|is)\s+(?:a|an)\s+(?:newborn|baby|infant|child|small child|boy|toddler)|Christ\s+Child|Child\s+Jesus|manger/i

  def self.young_jesus?(text)
    text.to_s.match?(YOUNG_JESUS)
  end
end
