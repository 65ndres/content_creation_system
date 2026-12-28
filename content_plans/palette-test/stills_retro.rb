# Retro screen-print test (the style of the old "Christian gospel" type and the
# early Daily Iron TikToks) in the Daily Iron palette: thin black ink lines,
# light hatching, flat color fills, risograph grain, a big sun disc. Redraws a
# few scenes (of any story) with the palette test story's cast with the cast portraits for faces only.
#   bin/rails runner content_plans/palette-test/stills_retro.rb SCENE_ID [SCENE_ID...]
RETRO_STYLE = <<~TEXT.squish
  Style: retro 1980s anime-style screen-print illustration, flat and clean like a vintage storybook print. Every shape
  is a solid flat color, and objects get at most one hard-edged flat shadow shape in a darker palette color (two-tone
  cel shading): mountains and rocks have a flat Night or Deep Teal shadow face beside a flat lit face; no gradients,
  no soft shading, no hatching, no texture. Thin, even black ink outlines around every shape. Wide landscapes with
  rounded hills, a winding pale path through them, and a distant town as simple flat buildings. The camera is always
  wide and pulled back: people are small, simple figures that take up no more than about a third of the picture's
  height, with plenty of landscape or room around them, never close-ups and never filling the frame. A large flat Antique Gold sun disc in the day; at night
  tiny four-point Bone White stars in the sky. Light rays only for a divine moment (an angel, a vision,
  the star of Bethlehem, a miracle): then a few straight flat Bone White rays. Every other scene has no rays, beams,
  sunbursts, or glow at all. Clothes are flat
  colors with a few simple fold lines. Faces are simple: a few ink lines for eyes, nose, mouth, and beard, no wrinkles
  or skin texture. Colors limited to night, deep teal, slate teal, steel blue, antique gold, pale gold, copper,
  leather brown, bone white, ash gray, and black ink; no pink, red, green, purple, or bright blue.
TEXT
RETRO_PALETTE = <<~TEXT.squish
  Palette roles: Steel Blue (dusty gray-blue) for the daytime sky; Slate Teal (muted mid-dark teal) for hills, rocks,
  and stone; Pale Gold (pale creamy gold) for walls, clouds, and paths; Antique Gold (muted warm gold) for the sun disc, sand,
  fields, and baskets; Copper (burnished orange-brown) for fire and small warm accents, never the sun; Leather Brown
  (dark reddish brown) for wood, boats, nets, and rope; Deep Teal (dark blue-green) and Night (near-black blue-green)
  for the sea, shadows, and outlines of distant shapes; Bone White (warm off-white) for robes, light, and highlights;
  Ash Gray (soft neutral gray) for gray hair and old stone. Skin is Pale Gold shaded with Antique Gold, or Copper.
TEXT
# STYLE=ligne: the clean-line European comic look (fine ink lines, flat fills,
# medium shots with large detailed figures), tried on Dec 27 from lock-screen ads.
LIGNE_STYLE = <<~TEXT.squish
  Style: clean-line European comic-book illustration (ligne claire), like a hand-inked graphic novel panel. Fine,
  even, confident black ink lines outline every shape, with detailed contours: every rock, stone block, fold of cloth,
  strand of hair, and leaf is drawn as a crisp outlined shape. Colors are flat fills with no gradients, no airbrush, and
  no soft shading; at most a few sparse fine ink hatching lines in the deepest shadows. Realistic adult proportions
  and expressive, carefully drawn faces with real features, no anime eyes. Rocks are faceted outlined boulders, stone walls
  are outlined blocks. A large flat Antique Gold sun disc low behind the scene when it is daytime or dawn. Medium or
  medium-wide shots where the people are large and clearly readable. Colors limited to night, deep teal, slate teal,
  steel blue, antique gold, pale gold, copper, leather brown, bone white, ash gray, and black ink; no pink, peach, red,
  green, purple, lavender, or bright blue, and reflections on water are Pale Gold, never peach or pink.
TEXT
LIGNE_PALETTE = <<~TEXT.squish
  Palette roles: Steel Blue (dusty gray-blue) for the sky; Slate Teal (muted mid-dark teal) and Steel Blue for rocks,
  cliffs, and stone, with Night (near-black blue-green) for the shadow facets; Deep Teal (dark blue-green) for the sea;
  Antique Gold (muted warm gold) for the sun disc and sand; Pale Gold (pale creamy gold) for highlights, paths, and
  light on water; Copper (burnished orange-brown) and Leather Brown (dark reddish brown) for robes, wood, boats, and
  nets; Bone White (warm off-white) for white robes and light; Ash Gray (soft neutral gray) for gray hair and old stone.
  Skin is Pale Gold shaded with Antique Gold, or Copper.
TEXT
# STYLE=lockscreen: the same look, with four crops of the lock-screen ads
# (style-refs/lockscreen-*.jpg) sent as style references and recolored.
LOCK_STYLE = <<~TEXT.squish
  Style: copy the drawing style of the style reference images exactly: a hand-inked manga and European comic
  illustration with fine black contour lines, solid black ink spot shadows in hair, folds, and crevices, sparse fine
  hatching, and flat screen-print color fills with no gradients. Realistic proportions and gritty, carefully drawn faces.
  Recolor everything into this palette only, mapping the references' colors: their sky blue becomes Steel Blue (dusty
  gray-blue), their lavender and purple rocks and clothes become Slate Teal (muted mid-dark teal) and Deep Teal (dark
  blue-green), their yellow and orange become Antique Gold (muted warm gold) and Copper (burnished orange-brown), their
  pink and salmon become Leather Brown (dark reddish brown) or Pale Gold (pale creamy gold), their white stays Bone White
  (warm off-white), and their black stays black ink and Night (near-black blue-green). No pink, salmon, peach, lavender,
  purple, bright blue, red, or green anywhere.
TEXT
LOCK_REFS_NOTE = "The last style reference images show only the drawing style, line work, and black ink shadows to copy: never copy their people, poses, scene, text, or colors."
REFS_NOTE = "The reference images give only each person's hair and beard color and clothing colors: redraw everyone in this picture's own style, never with the reference's anime look, shading, detail, lighting, or background."

def retro(prompt)
  body = prompt.sub(/Style: crisp modern TV anime key visual.*?(?=Vertical 9:16|\z)/m, "")
               .sub(/Colors limited to [^.]*\./, "")
               .sub("Create a crisp modern TV anime key visual of", "Create a retro 1980s anime-style screen-print illustration of")
               .gsub(/light bloom|soft lens flare|glowing sun|luminous skies/, "")
               .gsub(/walking along the Sea of Galilee/, "walking on the sandy shore beside the Sea of Galilee")
               .gsub(/(Medium )?[Cc]lose-up( shot)?|[Ee]xtreme close-up( of [^,.]*)?|[Tt]ight shot/, "Wide shot")
               .gsub(/with a soft Pale Gold \(pale creamy gold\) glow/, "")
  return "#{body.sub("retro 1980s anime-style screen-print illustration", "hand-inked comic illustration")} #{LOCK_STYLE}" if ENV["STYLE"] == "lockscreen"
  return "#{body} #{RETRO_PALETTE} #{RETRO_STYLE}" unless ENV["STYLE"] == "ligne"

  "#{body.sub("retro 1980s anime-style screen-print illustration", "clean-line European comic-book illustration")} #{LIGNE_PALETTE} #{LIGNE_STYLE}"
end

def draw(prompt, story, references)
  model = LeonardoClient::NANO_BANANA_2_MODEL
  payload = LeonardoClient.send(:image_generation_payload, model, prompt, story.story_type, references: references)
  response = LeonardoClient.send(:generate_asset, payload, LeonardoClient.send(:image_generation_endpoint, model))
  gen = LeonardoClient.send(:extract_generation_id, response) or return "no generation id: #{response.inspect[0, 200]}"
  60.times do
    sleep 10
    data = LeonardoClient.send(:generation_status_payload, LeonardoClient.check_asset_generation_status(gen))
    status = LeonardoClient.send(:generation_status_value, data)
    return LeonardoClient.send(:generation_image_url, LeonardoClient.send(:generation_first_image, data)) if status == "COMPLETE"
    return "FAILED" if status == "FAILED"
  end
  "timed out"
end

style_refs = if ENV["STYLE"] == "lockscreen"
  Dir[Rails.root.join("content_plans/palette-test/style-refs/lockscreen-*.jpg")].sort.map do |path|
    { "image" => { "id" => LeonardoClient.upload_init_image(path), "type" => "UPLOADED" }, "strength" => "HIGH" }
  end
else
  []
end
story = Story.find(ENV.fetch("CAST_STORY", "190")) # whose cast portraits are the references
ARGV.map(&:to_i).each do |id|
  base = retro(StoryJsonNormalizer.normalize_ai_image_prompts(Scene.find(id).ai_image_prompt).first)
  prompt, references = LeonardoClient.send(:with_cast_references, base, story, LeonardoClient::NANO_BANANA_2_MODEL)
  # Low strength: the portraits are detailed and shaded, the style is flat.
  references = references.map { |ref| ref.merge("strength" => ENV.fetch("REF_STRENGTH", "LOW")) }
  prompt = "#{prompt}\n#{REFS_NOTE}"
  if style_refs.any?
    references = references.first(LeonardoClient::MAX_NANO_BANANA_REFERENCES - style_refs.size) + style_refs
    prompt = "#{prompt}\n#{LOCK_REFS_NOTE}"
  end
  puts "RESULT #{id} #{ENV.fetch("LABEL", "retro")} #{draw(prompt, story, references)}"
end
