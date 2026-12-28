# Night look test, dark straight out of Leonardo (no recoloring afterwards):
# the darkness leads the prompt, the scene prompt's bright words become dark
# ones, the cast portraits give only faces and clothes, and (STYLE_REF=1) one
# dark example frame goes along as a lighting reference.
#   bin/rails runner content_plans/palette-test/stills_night.rb SCENE_ID [SCENE_ID...]
NIGHT_OPEN = <<~TEXT.squish
  A dark, low-key night scene. Most of the frame is in deep shadow: a near-black Night (near-black blue-green) sky
  with no daylight, a dark Deep Teal (dark blue-green) sea, dark Leather Brown (dark reddish brown) wet sand. The only
  light is a dying Copper (burnished orange-brown) glow on the horizon, a small fire, or an oil lamp, catching faces
  and hands. Jesus is always the brightest figure: his Bone White tunic and a soft Pale Gold glow around him stand out
  against the darkness.
TEXT
DARK_STYLE = <<~TEXT.squish
  Style: mature seinen anime key visual, hand-drawn cel animation with heavy, confident ink linework and hard-edged
  cel shading. Rugged, weathered men with strong jaws, broad shoulders, thick forearms, calloused hands, and intense,
  steady eyes; serious, grounded faces, never cute, soft, or delicate. Low-key lighting with deep shadows and hard rim
  light in Antique Gold and Copper. Gritty, grounded, cinematic, high contrast. No lens flare, sparkles, or bloom.
TEXT
STRICT = <<~TEXT.squish
  Only these colors: Night, Deep Teal, Slate Teal, Steel Blue, Antique Gold, Pale Gold, Copper, Leather Brown, Bone
  White, Ash Gray. Skin is Pale Gold shaded with Antique Gold and Copper, or Copper shaded with Leather Brown. No pink,
  red, green, purple, or bright blue.
TEXT
REFS_NOTE = "The character reference images give only each person's face, hair, beard, and clothes: ignore their bright lighting and plain background."
STYLE_NOTE = "The last reference image shows only the night lighting and darkness to match: copy its mood and exposure, never its people or place."

def night(prompt)
  body = prompt.sub(/Style: crisp modern TV anime key visual.*?picture-book look\./m, DARK_STYLE)
               .sub(/Colors limited to [^.]*\./, "")
               .sub("Create a crisp modern TV anime key visual of", "Create a dark, mature seinen anime key visual of")
               .gsub(/Antique Gold \(muted warm gold\) (sand|shore(line)?)/, 'dark Leather Brown \1 in shadow')
               .gsub(/Antique Gold (sand|shore(line)?)/, 'dark Leather Brown \1 in shadow')
               .gsub(/Antique Gold \(muted warm gold\) sunlight|sunlight|daylight|morning light|bright sun/i, "firelight")
               .gsub(/with a soft Pale Gold \(pale creamy gold\) glow/, "with a soft Pale Gold glow around him, the brightest figure in the dark")
  "#{NIGHT_OPEN} #{body} #{STRICT}"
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

story = Story.find(190)
style_id = nil
if ENV["STYLE_REF"]
  style_id = LeonardoClient.upload_init_image(Rails.root.join("content_plans/palette-test/night-lighting-reference.jpg").to_s)
  puts "STYLE_REF #{style_id}"
end
ARGV.map(&:to_i).each do |id|
  base = night(StoryJsonNormalizer.normalize_ai_image_prompts(Scene.find(id).ai_image_prompt).first)
  prompt, references = LeonardoClient.send(:with_cast_references, base, story, LeonardoClient::NANO_BANANA_2_MODEL)
  prompt = "#{prompt}\n#{REFS_NOTE}"
  label = "night"
  if style_id
    references = references.first(LeonardoClient::MAX_NANO_BANANA_REFERENCES - 1) +
                 [ { "image" => { "id" => style_id, "type" => "UPLOADED" }, "strength" => "MID" } ]
    prompt = "#{prompt}\n#{STYLE_NOTE}"
    label = "nightref"
  end
  puts "RESULT #{id} #{label} #{draw(prompt, story, references)}"
end
