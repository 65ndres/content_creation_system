# Palette test stills, without making a story: redraws a few scenes of the
# palette test story (190) with a strict "palette only" rule, skin included,
# once with the cast portraits as references and once without. Prints each
# image URL. Leonardo allows one pending generation at a time, so they run in turn.
#   bin/rails runner content_plans/palette-test/stills.rb SCENE_ID [SCENE_ID...]
# LOOK=dark swaps the anime style block for a darker, more masculine one.
STRICT = <<~TEXT.squish
  STRICT PALETTE: every color in the picture, including skin, lips, eyes, hair, shadows, highlights, and light, is one
  of only these ten: Night (near-black blue-green), Deep Teal (dark blue-green), Slate Teal (muted mid-dark teal),
  Steel Blue (dusty gray-blue), Antique Gold (muted warm gold), Pale Gold (pale creamy gold), Copper (burnished
  orange-brown), Leather Brown (dark reddish brown), Bone White (warm off-white), Ash Gray (soft neutral gray).
  Skin is Pale Gold with Antique Gold and Copper shading, or Copper with Leather Brown shading for darker skin.
  Eyes are Leather Brown or Night. No other hue anywhere: no pink, peach, red, orange-red, green, purple, or bright blue.
  Flat cel-shaded color areas in these ten colors only, like a limited-palette poster.
TEXT

DARK_STYLE = <<~TEXT.squish
  Style: mature seinen anime key visual, hand-drawn cel animation with heavy, confident ink linework and hard-edged
  cel shading. Rugged, weathered men with strong jaws, broad shoulders, thick forearms, calloused hands, and intense,
  steady eyes; serious, grounded faces, never cute, soft, or delicate. Dark, moody, low-key lighting: dusk, storm
  light, or firelight, with deep Night and Deep Teal shadows filling most of the frame and light only where it matters,
  hard rim light in Antique Gold and Copper. Heavy overcast or stormy skies, a rough dark sea, wind in hair and cloaks.
  Gritty, grounded, cinematic, high contrast. Not a storybook, watercolor, or picture-book look; no lens flare, sparkles, or bloom.
TEXT

# LOOK=darker: the dark style at dusk and night, lit by firelight and lamps.
NIGHT_LIGHT = <<~TEXT.squish
  Time and light: deep dusk turning to night, whatever the scene says about sun or daylight. Most of the frame,
  sky, sea, and shadows, is Night (near-black blue-green) and Deep Teal (dark blue-green). The only light is a thin
  Copper glow on the horizon where the sun has set, a charcoal fire, or an oil lamp: it falls on the faces and hands
  in hard Copper and Antique Gold rim light and leaves the rest in deep shadow. Strong chiaroscuro, like a single
  firelit frame from a dark, serious film.
TEXT

def strict(prompt)
  if %w[dark darker].include?(ENV["LOOK"])
    prompt = prompt.sub(/Style: crisp modern TV anime key visual.*?picture-book look\./m, DARK_STYLE)
                   .sub("Create a crisp modern TV anime key visual of", "Create a dark, mature seinen anime key visual of")
  end
  prompt = "#{prompt} #{NIGHT_LIGHT}" if ENV["LOOK"] == "darker"
  prompt.sub(/Colors limited to [^.]*\./, "")
        .gsub(/light bloom, soft lens flare/, "soft light")
        .gsub(/warm brown eyes/, "Leather Brown eyes")
        .gsub(/Natural sun-browned olive skin/i, "Copper skin")
        .gsub(/Dark brown expressive anime eyes/i, "Leather Brown expressive anime eyes") + " " + STRICT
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
ARGV.map(&:to_i).each do |id|
  scene = Scene.find(id)
  base = strict(StoryJsonNormalizer.normalize_ai_image_prompts(scene.ai_image_prompt).first)
  with_refs, references = LeonardoClient.send(:with_cast_references, base, story, LeonardoClient::NANO_BANANA_2_MODEL)
  puts "RESULT #{id} refs #{draw(with_refs, story, references)}"
  puts "RESULT #{id} norefs #{draw(base, story, [])}" unless ENV["REFS_ONLY"]
end
