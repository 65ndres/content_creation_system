# A test of the Daily Iron app palette (serenity repo, constants/palette.json)
# as the only colors of the anime videos. Copies "Christian gospel (anime)" into
# "Christian gospel (anime, Daily Iron palette)" with its own cast style
# ("anime-iron"), and adds only the characters the test story needs, redrawn in
# the palette. Nothing existing changes.
#   bin/rails runner content_plans/palette-test/build.rb
PALETTE = <<~TEXT.squish
  PALETTE (the only colors allowed, use these exact names): Night, Deep Teal, Slate Teal, Steel Blue, Antique Gold,
  Pale Gold, Copper, Leather Brown, Bone White, Ash Gray. Night is a near-black blue-green. Deep Teal is a dark
  blue-green. Slate Teal is a muted mid-dark teal. Steel Blue is a dusty gray-blue. Antique Gold is a muted warm gold.
  Pale Gold is a pale creamy gold. Copper is a warm burnished orange-brown. Leather Brown is a dark reddish brown.
  Bone White is a warm off-white. Ash Gray is a soft neutral gray. Write each color with its description the first
  time it appears in a prompt, for example 'Deep Teal (dark blue-green)'. Roles: Night and Deep Teal for night skies,
  deep water, and shadows; Steel Blue for daytime skies, distant hills, and the surface of the sea; Slate Teal for
  stone, rocks, and hills in shade; Antique Gold for sunlight, sand, fields, and holy light; Pale Gold for the
  brightest glow, the sky near the sun, and light on faces; Copper for fire, lamps, sunsets, and warm accents;
  Leather Brown for wood, boats, earth, rope, and leather; Bone White for white garments and the brightest highlights;
  Ash Gray for mist, old stone, and gray hair. Name a palette color for every major element of every scene. People's
  skin is drawn in natural skin tones, the only colors outside the palette; nothing else uses any other color.
TEXT
STYLE_COLORS = "Colors limited to night, deep teal, slate teal, steel blue, antique gold, pale gold, copper, leather " \
               "brown, bone white, and ash gray, with natural skin tones; no bright red, green, purple, pink, or saturated blue."
JESUS_OLD = "Jesus with long wavy brown hair, a full brown beard, and warm brown eyes, wearing a long plain off-white linen " \
            "tunic with a deep terracotta red mantle draped diagonally over one shoulder and across his chest"
JESUS_NEW = "Jesus with long wavy Leather Brown hair, a full Leather Brown beard, and warm brown eyes, wearing a long plain " \
            "Bone White linen tunic with a Copper mantle draped diagonally over one shoulder and across his chest"

CAST = [
  [ "Jesus", [ "Jesus Christ", "Christ" ],
    "#{JESUS_NEW.sub('Jesus with', 'Jesus, a man of about thirty, with')}, and simple Leather Brown sandals" ],
  [ "Peter", [ "Simon Peter", "Saint Peter", "Cephas", "Simon son of John" ],
    "a broad-shouldered fisherman of about fifty with short curly Ash Gray hair, a full rounded Ash Gray beard, a weathered tanned face, and thick eyebrows, wearing a Steel Blue tunic with an Antique Gold rope belt and a Leather Brown cloak" ],
  [ "Andrew", [ "Saint Andrew" ],
    "a lean fisherman of about forty-five with short wavy Night black hair, a short rounded Night black beard, and a friendly face, wearing an Antique Gold tunic and a Slate Teal cloak" ],
  [ "James son of Zebedee", [ "James", "James the Greater", "Saint James the Greater", "James the son of Zebedee" ],
    "a sturdy fisherman of about thirty-five with thick Night black hair, a short Night black beard, and intense dark eyes, wearing a Deep Teal tunic and a Pale Gold cloak" ],
  [ "John the Apostle", [ "John", "the beloved disciple", "Saint John the Apostle", "John son of Zebedee" ],
    "a gentle young man of about twenty with a smooth beardless face, shoulder-length wavy Copper brown hair, and soft brown eyes, wearing a Pale Gold tunic and a Steel Blue cloak" ]
].freeze

project = Project.find_by!(name: "Promesas")
source = project.story_types.find_by!(name: "Christian gospel (anime)")
paragraphs = source.scenes_json_prompts.split(/\n\s*\n/).map do |p|
  if p.start_with?("COLOR AND LIGHT")
    PALETTE
  elsif p.start_with?("Start every image prompt")
    p.sub("Rich saturated color.", STYLE_COLORS)
  elsif p.start_with?("PEOPLE MUST LOOK THE SAME")
    p.gsub(JESUS_OLD, JESUS_NEW)
     .sub("off-white swaddling cloths with a soft white-gold glow", "Bone White swaddling cloths with a soft Pale Gold glow")
     .sub("a plain off-white tunic", "a plain Bone White tunic")
     .sub("No one else wears an off-white tunic with a terracotta red mantle.", "No one else wears a Bone White tunic with a Copper mantle.")
     .sub("white feathered wings, a flowing white robe, and a soft golden halo", "Bone White feathered wings, a flowing Bone White robe, and a soft Pale Gold halo")
     .sub("indigo, ochre, olive, rust, sand, and sky-blue tunics", "Deep Teal, Slate Teal, Steel Blue, Antique Gold, Copper, and Leather Brown tunics")
     .sub("'elderly, silver-gray hair and beard, indigo wool tunic, ochre sash'", "'elderly, Ash Gray hair and beard, Deep Teal wool tunic, Antique Gold sash'")
     .sub("any light on him is a soft white-gold glow", "any light on him is a soft Pale Gold glow")
  else
    p
  end
end
scenes = paragraphs.join("\n\n")
abort "palette paragraph not placed" unless scenes.include?(PALETTE) && scenes.include?(STYLE_COLORS) && scenes.include?(JESUS_NEW)
leftover = scenes.scan(/terracotta|indigo|ochre|olive|turquoise|sky-blue|white-gold|COLOR AND LIGHT/i).uniq
abort "leftover colors: #{leftover.inspect}" if leftover.any?

style_core = source.visual_style.sub("Rich saturated color.", STYLE_COLORS)
type = project.story_types.find_or_initialize_by(name: "Christian gospel (anime, Daily Iron palette)")
type.assign_attributes(source.attributes.slice(*%w[story_prompt_text scene_text_min_chars scene_text_max_chars image_width
  image_height output_width output_height voice_id brand_assets extend_cast render_settings outro_video_id])
  .merge("scenes_json_prompts" => scenes, "visual_style" => style_core, "cast" => [], "cast_style" => "anime-iron"))
type.save!
puts "story type ##{type.id} #{type.name}"

CAST.each do |name, aliases, look|
  member = project.cast_members.find_or_initialize_by(style: "anime-iron", name: name)
  member.update!(aliases: aliases, look: look)
  member.generate_portrait!
  puts "drawing #{name}"
end
