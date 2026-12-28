# The ink comic look on Nano Banana 2, so the cast portraits still work:
# pictures drawn on Phoenix (style-refs/phoenix/) go along as style examples,
# first to redraw a character's portrait in the ink style (from their
# anime-iron portrait), then to draw a scene with those ink portraits.
#   bin/rails runner content_plans/palette-test/stills_ink_nano.rb
INK_STYLE = <<~TEXT.squish
  Style: hand-inked graphic novel illustration, exactly like the style example images: scratchy confident black brush
  and pen contour lines, solid black ink shadow shapes in hair, beards, cloth folds, and rock cracks, sparse fine
  hatching, and flat screen-print color fills with no gradients, no glow, no bloom, and no lens flare. Realistic
  proportions and grounded, realistic faces drawn with ink lines, never anime eyes, never cartoon. Colors only: dusty
  steel blue, deep teal, slate teal, antique gold (muted mustard gold), pale gold, copper, leather brown, bone white,
  ash gray, and black ink; no pink, peach, purple, lavender, red, green, yellow, or bright blue.
TEXT
STYLE_NOTE = "The style example images show only the drawing style, ink work, and colors to copy: never copy their people, faces, poses, or places."

def reference(id, type, strength)
  { "image" => { "id" => id, "type" => type }, "strength" => strength }
end

# Returns [image_url, image_id].
def draw(prompt, references)
  model = LeonardoClient::NANO_BANANA_2_MODEL
  payload = LeonardoClient.send(:image_generation_payload, model, prompt, Story.find(190).story_type, references: references)
  response = LeonardoClient.send(:generate_asset, payload, LeonardoClient.send(:image_generation_endpoint, model))
  gen = LeonardoClient.send(:extract_generation_id, response) or raise "no generation id: #{response.inspect[0, 200]}"
  60.times do
    sleep 10
    data = LeonardoClient.send(:generation_status_payload, LeonardoClient.check_asset_generation_status(gen))
    status = LeonardoClient.send(:generation_status_value, data)
    raise "generation failed" if status == "FAILED"
    next unless status == "COMPLETE"

    image = LeonardoClient.send(:generation_first_image, data)
    return [ LeonardoClient.send(:generation_image_url, image), image["id"].to_s ]
  end
  raise "timed out"
end

style_ids = %w[fire window magi].map do |name|
  LeonardoClient.upload_init_image(Rails.root.join("content_plans/palette-test/style-refs/phoenix/#{name}.jpg").to_s)
end
sleep 5
styles = style_ids.map { |id| reference(id, "UPLOADED", "HIGH") }

LOOKS = {
  "Jesus" => "a man of about thirty with long wavy brown hair, a full brown beard, and warm brown eyes, in a long bone white tunic with a copper mantle over one shoulder, and leather sandals",
  "Peter" => "a broad-shouldered fisherman of about fifty with short curly gray-white hair, a full rounded gray-white beard, and a weathered face, in a steel blue tunic with a rope belt and a leather brown cloak"
}.freeze

portraits = LOOKS.to_h do |name, look|
  member = CastMember.find_by!(style: "anime-iron", name: name)
  prompt = <<~TEXT.squish
    Character design portrait of #{name}: #{look}. One person only, standing, full figure from head to feet, facing
    the viewer with a calm, kind expression, both hands visible, on a plain flat pale gold background with nothing else.
    Reference image 1 shows who this is: keep the same face, age, hair, and beard, but redraw him completely in the ink
    style below. Reference images 2 to 4 are style examples. #{STYLE_NOTE} #{INK_STYLE} No text or labels.
  TEXT
  url, id = draw(prompt, [ reference(member.portrait_image_id, "GENERATED", "MID") ] + styles)
  puts "PORTRAIT #{name} #{id} #{url}"
  [ name, id ]
end

scene = <<~TEXT.squish
  Create a hand-inked graphic novel illustration: dawn on the beach of the Sea of Galilee. Jesus sits beside a small
  charcoal fire with fish and bread on the coals and looks at Peter, who sits across the fire with his head lowered,
  listening. Medium shot of both men, the fire's copper glow on their faces, the deep teal sea and a fishing boat behind
  them, a large flat antique gold sun disc rising over bare rocky hills, no palm trees.
  Reference image 1 is Jesus: #{LOOKS['Jesus']}. Reference image 2 is Peter: #{LOOKS['Peter']}. Draw each exactly like
  his reference image, with the same face, hair, beard, and clothes. Reference images 3 to 5 are style examples.
  #{STYLE_NOTE} #{INK_STYLE} Vertical 9:16, full-bleed, no border, no text.
TEXT
url, = draw(scene, [ reference(portraits["Jesus"], "GENERATED", "HIGH"), reference(portraits["Peter"], "GENERATED", "HIGH") ] + styles)
puts "SCENE #{url}"
