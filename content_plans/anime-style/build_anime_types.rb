# Builds the anime story types from the paper relief ones: the Gospel (#7) and
# the 8 series types. Each keeps its story prompt, voice, sizes, outro and
# series look, and swaps the art style: anime color and light, a short anime
# style block (the Mac test's fixes: sharper TV anime, required close-ups and
# low angles, no "Japanese", Judean architecture only, angels look like no
# one else, ages for everyone else) and the shared "anime" cast (CastMember).
#   bin/rails runner content_plans/anime-style/build_anime_types.rb [--dry-run]
# Saves each type (created or updated by name) and writes the seeds entries to
# content_plans/anime-style/anime_story_types.yml.
require "yaml"

SOURCES = [
  "Christian gospel (paper relief)",
  "Promesas weekly series (paper relief)",
  "Saint of the Month (paper relief)",
  "The Twelve (paper relief)",
  "Moments that Shaped the Church (paper relief)",
  "Faith Explained (paper relief)",
  "Signs & Symbols (paper relief)",
  "Sunday Prayer (paper relief)",
  "Feast Day (paper relief)"
].freeze

OPENER = "Create a crisp modern TV anime key visual of..."
STYLE_CORE = "Style: crisp modern TV anime key visual, hand-drawn cel animation. Clean thin dark linework, high-contrast cel " \
             "shading with bold shadow shapes and warm rim light, expressive anime eyes with glossy irises, detailed hair " \
             "strands. Hand-painted backgrounds with towering cumulus clouds and luminous skies. Cinematic light: glowing " \
             "sun, light bloom, soft lens flare. Rich saturated color. Not a storybook, watercolor, or picture-book look."
STYLE_BLOCK = "#{STYLE_CORE} Vertical 9:16, full-bleed artwork with no border, frame, or margin. " \
              "No text, subtitles, speech bubbles, watermark, or logo."

COLOR = "COLOR AND LIGHT: there is no fixed palette, but keep the look warm, luminous, and cinematic. Daytime skies are " \
        "bright turquoise or soft blue with large white cumulus clouds; dawn and dusk skies are gold, peach, and pink; night " \
        "skies are deep indigo full of stars; the sea is deep teal and turquoise; fire and divine power are fiery orange and " \
        "gold. Holy light and divine presence are a soft white-gold glow with light bloom. Name the main colors and the light " \
        "source of every scene (for example, 'golden late-afternoon sun low over a deep teal Sea of Galilee under a turquoise " \
        "sky with towering white clouds')."

START = "Start every image prompt with '#{OPENER}' Describe the camera for every image like an anime episode, and vary the " \
        "shot from scene to scene: an extreme close-up of the eyes or hands, a low-angle hero shot, a wide establishing shot " \
        "with small figures under a huge sky, an over-the-shoulder shot, or a figure seen from behind facing the horizon. " \
        "Every video needs at least one extreme close-up and one low-angle shot; use close-ups for the most emotional beats, " \
        "and never use the same kind of shot twice in a row. End every image prompt with this exact style block, copied " \
        "word for word: '#{STYLE_BLOCK}'"

ARCHITECTURE = " Buildings are first-century Judean or Roman-era Mediterranean (limestone walls, flat roofs, Herod's Temple, " \
               "Roman columns), unless the beat is set in a later century or another country, which then gets that place's " \
               "own architecture; never draw Asian, Japanese, Chinese, or Indian temples, shrines, or pagodas."

JESUS = "Jesus with long wavy brown hair, a full brown beard, and warm brown eyes, wearing a long plain off-white linen " \
        "tunic with a deep terracotta red mantle draped diagonally over one shoulder and across his chest"

PEOPLE = "PEOPLE MUST LOOK THE SAME IN EVERY IMAGE. Characters listed under 'Characters with a fixed design' have a " \
         "reference portrait that is added to every image automatically: call each of them by exactly that name every time " \
         "they are on screen (for example 'Peter', 'John the Apostle', 'the Virgin Mary'), and do not describe their face, " \
         "age, hair, beard, or clothes. Jesus always appears exactly as: '#{JESUS}'. Copy that wording in every prompt that " \
         "shows him; never change his clothing or colors, and any light on him is a soft white-gold glow. Only in scenes of " \
         "the Passion (his arrest, scourging, carrying the cross, and the crucifixion) add 'and a crown of thorns'; never add " \
         "it anywhere else. Exception: when the beat is about his conception, birth, or childhood (the Annunciation, the " \
         "Nativity, the manger, the shepherds, the Magi, the Presentation, the Holy Family, the boy Jesus in the temple), show " \
         "Jesus as a newborn baby with a small round beardless baby face, wrapped in off-white swaddling cloths with a soft " \
         "white-gold glow, or as a small child or boy in a plain off-white tunic, never with a beard or the adult mantle. In " \
         "parables, the master, lord, king, bridegroom, landowner, shepherd, or father figure is drawn exactly as Jesus, with " \
         "the same exact wording, and is called 'the master (shown as Jesus)' or the matching role. No one else wears an " \
         "off-white tunic with a terracotta red mantle. Angels always have large white feathered wings, a flowing white robe, " \
         "and a soft golden halo of light; no human ever wears wings, a halo, or an angel's white robe, and no human shares an " \
         "angel's colors. For any other person who is on screen, write one fixed look of no more than 15 words the first time " \
         "they appear: their age (child, young, middle-aged, or elderly), hair and beard color, and a first-century garment " \
         "with one or two colors (for example 'elderly, silver-gray hair and beard, indigo wool tunic, ochre sash'), and repeat " \
         "it word for word in every later scene that shows them. Give groups a mix of indigo, ochre, olive, rust, sand, and " \
         "sky-blue tunics. Every person is drawn in the anime style; for each person on screen, name their emotion and " \
         "expression in a few words (for example 'eyes wide with awe', 'a gentle, knowing smile', 'tears shining in his " \
         "eyes'). Do not depict God the Father or the Holy Spirit as a human figure; parable figures drawn as Jesus are the " \
         "only exception. Show divine presence through light, fire, cloud, wind, a dove, the temple, or creation."

LENGTH = "Each image prompt must be no longer than 2500 characters, including the style block."

PALETTE_WORDS = {
  "Cerulean Blue (medium teal blue)" => "turquoise", "Marigold Orange (bright warm orange)" => "warm orange",
  "Mustard Yellow (muted golden mustard)" => "golden yellow", "Cerulean Blue" => "turquoise",
  "Marigold Orange" => "warm orange", "Mustard Yellow" => "golden yellow", "Soft White" => "white",
  "Deep Navy" => "deep indigo", "Dusty Pink" => "soft pink", "Lavender" => "lavender", "Coral" => "coral",
  "Vermilion" => "vermilion", "crafted in paper, " => "", "as a layered paper object in close-up" => "as a glowing detailed object in close-up"
}.freeze
LEFTOVER = /paper|cut-paper|Soft White|Dusty Pink|Cerulean|Marigold|Mustard Yellow|Deep Navy|Vermilion|dot eyes|PALETTE/

def convert_paragraph(paragraph)
  text = paragraph.strip
  return COLOR if text.start_with?("PALETTE")
  return START if text.start_with?("Start every image prompt")
  return PEOPLE if text.start_with?("For every person shown", "PEOPLE MUST LOOK THE SAME")
  return LENGTH if text.start_with?("Each image prompt must be no longer than")

  converted = PALETTE_WORDS.reduce(text) { |t, (from, to)| t.gsub(from, to) }
  converted += ARCHITECTURE if text.start_with?("Keep every scene")
  converted
end

dry_run = ARGV.include?("--dry-run")
project = Project.find_by!(name: "Promesas")
entries = SOURCES.map do |source_name|
  source = project.story_types.find_by!(name: source_name)
  name = source_name.sub("(paper relief)", "(anime)")
  scenes = source.scenes_json_prompts.split(/\n\s*\n/).map { |p| convert_paragraph(p) }.join("\n\n")
  leftovers = scenes.scan(LEFTOVER).uniq + source.story_prompt_text.to_s.scan(LEFTOVER).uniq
  abort "#{name}: leftover paper relief words #{leftovers.inspect}" if leftovers.any?
  abort "#{name}: a style paragraph was not replaced" unless [ COLOR, START, PEOPLE ].all? { |p| scenes.include?(p) }

  attrs = {
    "story_prompt_text" => source.story_prompt_text, "scenes_json_prompts" => scenes,
    "scene_text_min_chars" => source.scene_text_min_chars, "scene_text_max_chars" => source.scene_text_max_chars,
    "image_width" => source.image_width, "image_height" => source.image_height,
    "output_width" => source.output_width, "output_height" => source.output_height,
    "voice_id" => source.voice_id, "visual_style" => "#{OPENER}\n#{STYLE_CORE}",
    "brand_assets" => source.brand_assets.presence || {}, "cast" => [], "extend_cast" => true,
    "cast_style" => "anime", "render_settings" => source.render_settings
  }
  unless dry_run
    type = project.story_types.find_or_initialize_by(name: name)
    type.assign_attributes(attrs.merge("outro_video" => source.outro_video))
    type.save!
    puts "saved ##{type.id} #{name} (#{scenes.size} chars)"
  end
  { "name" => name, "project" => project.name }.merge(attrs).merge("outro_video" => source.outro_video&.name)
end

path = File.join(__dir__, "anime_story_types.yml")
File.write(path, entries.to_yaml.sub(/\A---\n/, ""))
puts "#{dry_run ? 'would save' : 'saved'} #{entries.size} types; seeds entries in #{path}"
