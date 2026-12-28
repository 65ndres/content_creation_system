# The ink comic look on Nano Banana 2, shared by the ink test scripts: the
# style text, and three of our own Phoenix pictures as style examples.
module InkStyle
  INK_STYLE = <<~TEXT.squish
    Style: hand-inked graphic novel illustration, exactly like the style example images: scratchy confident black brush
    and pen contour lines, solid black ink shadow shapes in hair, beards, cloth folds, and rock cracks, sparse fine
    hatching, and flat screen-print color fills with no gradients, no glow, no bloom, and no lens flare. Realistic
    proportions and grounded, realistic faces drawn with ink lines, never anime eyes, never cartoon. Colors only: dusty
    steel blue, deep teal, slate teal, antique gold (muted mustard gold), pale gold, copper, leather brown, bone white,
    ash gray, and black ink; no pink, peach, purple, lavender, red, green, yellow, or bright blue.
  TEXT
  STYLE_NOTE = "The style example images show only the drawing style, ink work, and colors to copy: never copy their people, faces, poses, or places."
  STYLE_EXAMPLES = %w[fire window magi].freeze

  module_function

  def reference(id, type, strength)
    { "image" => { "id" => id, "type" => type }, "strength" => strength }
  end

  def style_references
    ids = STYLE_EXAMPLES.map do |name|
      LeonardoClient.upload_init_image(Rails.root.join("content_plans/palette-test/style-refs/phoenix/#{name}.jpg").to_s)
    end
    sleep 5 # let the uploads reach the CDN
    ids.map { |id| reference(id, "UPLOADED", "HIGH") }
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
end
