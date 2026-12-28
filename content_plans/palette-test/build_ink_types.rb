# Builds the ink comic story types from the anime ones: each keeps its story
# prompt, voice, sizes, outro and series rules, and swaps the art style for the
# hand-inked graphic novel look in the Daily Iron palette, the shared "ink" cast
# (build_ink_cast.rb), and three of our own Phoenix pictures as style examples
# (style-refs/phoenix/, uploaded once; StoryType#style_reference_ids).
#   bin/rails runner content_plans/palette-test/build_ink_types.rb [--dry-run]
# Saves each type (created or updated by name) and writes the seeds entries to
# content_plans/palette-test/ink_story_types.yml.
require "yaml"
load Rails.root.join("content_plans/palette-test/ink_style.rb").to_s

SOURCES = [
  "Christian gospel (anime)", "Promesas weekly series (anime)", "Saint of the Month (anime)", "The Twelve (anime)",
  "Moments that Shaped the Church (anime)", "Faith Explained (anime)", "Signs & Symbols (anime)",
  "Sunday Prayer (anime)", "Feast Day (anime)"
].freeze

OPENER = "Create a hand-inked graphic novel illustration of..."
STYLE_CORE = InkStyle::INK_STYLE.sub("exactly like the style example images", "like the style example images")
STYLE_BLOCK = "#{STYLE_CORE} Vertical 9:16, full-bleed artwork with no border, frame, or margin. " \
              "No text, subtitles, speech bubbles, watermark, or logo."

COLOR = <<~TEXT.squish
  COLOR AND LIGHT: use only the Daily Iron palette, as flat screen-print fills with black ink shadows: deep teal and
  near-black night for night skies, deep water, and shadows; dusty steel blue for daytime skies, distant hills, and the
  sea; slate teal for stone, rocks, and hills in shade; antique gold (muted mustard gold) for sunlight, sand, fields,
  and the sun; pale gold for the brightest sky and light on faces; copper for fire, lamps, sunsets, and warm accents;
  leather brown for wood, boats, earth, rope, and leather; bone white for white garments and highlights; ash gray for
  mist, old stone, and gray hair. People have natural skin tones. No pink, peach, purple, lavender, red, green, yellow,
  or bright blue. The sun is a large flat antique gold disc; there is no glow, bloom, lens flare, or haze. Divine
  moments (an angel, a vision, the star of Bethlehem, a miracle) get a few straight flat bone white or pale gold rays;
  every other scene has no rays or beams. Name the main colors and the light source of every scene (for example,
  'a flat antique gold sun low over a deep teal Sea of Galilee under a dusty steel blue sky').
TEXT

START = "Start every image prompt with '#{OPENER}' Describe the camera for every image like a graphic novel panel, and vary " \
        "the shot from scene to scene: a close-up of a face or hands, a low-angle shot, a wide establishing shot with " \
        "small figures in a large landscape, an over-the-shoulder shot, or a figure seen from behind facing the horizon. " \
        "Every video needs at least one close-up and one low-angle shot; use close-ups for the most emotional beats, and " \
        "never use the same kind of shot twice in a row. End every image prompt with this exact style block, copied word " \
        "for word: '#{STYLE_BLOCK}'"

PEOPLE = "PEOPLE MUST LOOK THE SAME IN EVERY IMAGE. Characters listed under 'Characters with a fixed design' have a " \
         "reference portrait that is added to every image automatically: call each of them by exactly that name every time " \
         "they are on screen (for example 'Jesus', 'Peter', 'John the Apostle', 'the Virgin Mary', 'Elder Wise Man'), and " \
         "do not describe their face, age, hair, beard, or clothes. Only in scenes of the Passion (his arrest, scourging, " \
         "carrying the cross, and the crucifixion) add 'Jesus, with a crown of thorns'; never add it anywhere else. When the " \
         "beat is about his conception, birth, or childhood (the Annunciation, the Nativity, the manger, the shepherds, the " \
         "Magi, the Presentation, the Holy Family), call him 'Baby Jesus' when he is a newborn or 'Child Jesus' when he is a " \
         "small child, every time, and never with a beard or the adult mantle. In parables, the master, lord, king, " \
         "bridegroom, landowner, shepherd, or father figure is Jesus and is called 'the master (Jesus)' or the matching " \
         "role with '(Jesus)'. No one else wears a bone white tunic with a copper mantle. Angels always have large bone " \
         "white feathered wings, a flowing bone white robe, and a flat antique gold halo disc; no human ever wears wings, a " \
         "halo, or an angel's robe. For any other person who is on screen, write one fixed look of no more than 15 words " \
         "the first time they appear: their age (child, young, middle-aged, or elderly), hair and beard color, and a " \
         "first-century garment with one or two palette colors (for example 'elderly, ash gray hair and beard, deep teal " \
         "wool tunic, antique gold sash'), and repeat it word for word in every later scene that shows them. Give groups a " \
         "mix of deep teal, slate teal, steel blue, antique gold, copper, and leather brown tunics. Every person is drawn in " \
         "the ink style with realistic, grounded faces; for each person on screen, name their emotion and expression in a " \
         "few words (for example 'eyes wide with awe', 'a gentle, knowing smile', 'tears in his eyes'). Do not depict God " \
         "the Father or the Holy Spirit as a human figure; parable figures drawn as Jesus are the only exception. Show " \
         "divine presence through flat light rays, fire, cloud, wind, a dove, the temple, or creation."

# Color and light words other paragraphs of some types still use.
WORDS = {
  "turquoise" => "steel blue", "sky-blue" => "steel blue", "indigo" => "deep teal", "ochre" => "antique gold",
  "olive" => "slate teal", "peach" => "pale gold", "pink" => "pale gold", "white-gold" => "pale gold",
  "soft glow" => "flat light", "glowing" => "lit", "glows" => "shines", "glow" => "light", "light bloom" => "flat light rays",
  "anime" => "graphic novel"
}.freeze
LEFTOVER = /anime|bloom|lens flare|turquoise|indigo|ochre|olive|sky-blue|terracotta|white-gold|pink|peach|glow/i

def convert_paragraph(paragraph)
  text = paragraph.strip
  return COLOR if text.start_with?("COLOR AND LIGHT")
  return START if text.start_with?("Start every image prompt")
  return PEOPLE if text.start_with?("PEOPLE MUST LOOK THE SAME")

  WORDS.reduce(text) { |t, (from, to)| t.gsub(/\b#{Regexp.escape(from)}\b/i, to) }
end

dry_run = ARGV.include?("--dry-run")
project = Project.find_by!(name: "Promesas")
existing = project.story_types.where(cast_style: "ink").where.not(style_reference_ids: []).first
style_ids = existing&.style_reference_ids.presence ||
            (dry_run ? [] : InkStyle.style_references.map { |ref| ref.dig("image", "id") })

entries = SOURCES.map do |source_name|
  source = project.story_types.find_by!(name: source_name)
  name = source_name.sub("(anime)", "(ink)")
  scenes = source.scenes_json_prompts.split(/\n\s*\n/).map { |p| convert_paragraph(p) }.join("\n\n")
  leftovers = (scenes.gsub(STYLE_BLOCK, "").gsub(COLOR, "").gsub(PEOPLE, "") + source.story_prompt_text.to_s).scan(LEFTOVER).uniq
  abort "#{name}: leftover anime words #{leftovers.inspect}" if leftovers.any?
  abort "#{name}: a style paragraph was not replaced" unless [ COLOR, START, PEOPLE ].all? { |p| scenes.include?(p) }

  attrs = {
    "story_prompt_text" => source.story_prompt_text, "scenes_json_prompts" => scenes,
    "scene_text_min_chars" => source.scene_text_min_chars, "scene_text_max_chars" => source.scene_text_max_chars,
    "image_width" => source.image_width, "image_height" => source.image_height,
    "output_width" => source.output_width, "output_height" => source.output_height,
    "voice_id" => source.voice_id, "visual_style" => "#{OPENER}\n#{STYLE_CORE}",
    "brand_assets" => source.brand_assets.presence || {}, "cast" => [], "extend_cast" => true,
    "cast_style" => "ink", "style_reference_ids" => style_ids.dup, "render_settings" => source.render_settings
  }
  unless dry_run
    type = project.story_types.find_or_initialize_by(name: name)
    type.assign_attributes(attrs.merge("outro_video" => source.outro_video))
    type.save!
    puts "saved ##{type.id} #{name} (#{scenes.size} chars)"
  end
  { "name" => name, "project" => project.name }.merge(attrs).merge("outro_video" => source.outro_video&.name)
end

path = File.join(__dir__, "ink_story_types.yml")
File.write(path, entries.to_yaml.sub(/\A---\n/, ""))
puts "#{dry_run ? 'would save' : 'saved'} #{entries.size} types; style examples #{style_ids.inspect}; seeds entries in #{path}"
