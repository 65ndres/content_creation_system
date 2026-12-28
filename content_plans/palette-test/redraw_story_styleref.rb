# Redraws every scene of a story on Leonardo Phoenix with Style Reference (the
# palette-recolored lock-screen crops in style-refs/palette/), puts each new
# picture in place of the old one, and rebuilds the scene videos so the story's
# final video is assembled again. The old images_data is saved first so the
# anime version can be restored (RESTORE=1).
#   bin/rails runner content_plans/palette-test/redraw_story_styleref.rb STORY_ID
#   RESTORE=1 bin/rails runner content_plans/palette-test/redraw_story_styleref.rb STORY_ID
#   ONLY=2059,2060 to redraw some scenes only.
require "net/http"

PHOENIX = "de7d3faf-762f-48e0-b3b7-9d0ac3a3fcf3"
STYLE_REFERENCE = 166
INK = "Hand-inked comic illustration with fine black contour lines, solid black ink shadows in hair and cloth folds, sparse fine hatching, and flat screen-print color fills."
COLORS = "Colors only: dusty steel blue, deep teal, slate teal, antique gold (muted mustard gold), pale gold, copper, leather brown, bone white, ash gray, black ink. No pink, peach, purple, lavender, red, green, yellow, or bright blue. Vertical, no text, no letters."

LOOKS = {
  "WOMAN"  => "a woman of about thirty-five with dark hair in a low bun and a gentle face, in a long steel blue dress and a pale gold shawl",
  "MARY"   => "the Virgin Mary, a young woman of about twenty with a gentle oval face and long dark brown hair under a steel blue mantle over her head, in a long bone white dress",
  "BABY"   => "the newborn baby Jesus with a small round smooth baby face, wrapped in bone white swaddling cloths",
  "MAGI"   => "three Wise Men: an elderly one with deep brown skin and a long silver beard in a deep teal robe and headcloth; a middle-aged one with olive skin and a short dark beard in a copper turban and copper robe; and a clean-shaven young adult one with long black hair in an antique gold headwrap and leather brown cloak"
}.freeze

SCENES = {
  2059 => "Dawn inside a simple old stone home: WOMAN stands by an open wooden window, hands on the sill, looking up with quiet hope at a fading star above distant flat rooftops. Wide shot of the calm room, a large flat antique gold sun disc low on the horizon.",
  2060 => "Night on a quiet dusty road in the desert hills: MAGI stand still, hands raised in wonder, looking up at one bright star. Low-angle wide shot, deep teal night sky with small four-point stars.",
  2061 => "Inside a quiet stone church with arched windows: WOMAN kneels on the stone floor, hands folded over a closed book, eyes lowered in peaceful prayer. Medium-wide shot, dawn light through the windows.",
  2062 => "Inside a simple limestone house in Bethlehem: MARY sits holding BABY and looks calmly toward the doorway, where MAGI wait reverently. Seen over the Wise Men's shoulders.",
  2063 => "Dawn inside a simple stone home: WOMAN stands by the window seen from behind, looking out at old flat rooftops and a large flat antique gold sun disc rising.",
  2064 => "Inside a simple limestone house in Bethlehem: MARY holds BABY and looks at him tenderly while MAGI kneel before them with heads bowed in worship. High-angle medium-wide shot.",
  2065 => "Inside a quiet stone church: WOMAN kneels with hands clasped, turning her eyes toward a quiet side aisle where a narrow path of dawn light falls across the stones. Seen over her shoulder.",
  2066 => "Dawn inside a simple stone home: WOMAN stands by the window with hands open, eyes lifted in prayer, looking out toward a single bright morning star low over the distant town of Bethlehem. Wide, symmetrical, still composition.",
  2067 => "Early dawn on the road at the edge of Bethlehem: MAGI seen from behind look up with hope at a bright star shining over the town's flat-roofed limestone houses.",
  2068 => "A long stone church aisle: WOMAN kneels at the far end before a simple altar, hands folded, with patient trust. Wide centered shot down the aisle, dawn light from high windows.",
  2069 => "Before dawn on a dim road through bare hills: exactly three men, no one else, MAGI, walk on side by side with hands near their chests, looking up with trust at a pale break in the cloudy sky. Side view, medium-wide shot.",
  2070 => "Dawn by a stone window: WOMAN raises her open hands in quiet joy toward the morning light on the window frame. Medium shot, her face and hands clearly visible.",
  2071 => "Inside a simple limestone house in Bethlehem: MARY sits on a low stool holding BABY in her arms, the baby clearly visible; before them MAGI kneel and set small simple gifts on the floor with humble faces. Medium-wide shot.",
  2072 => "Inside a quiet stone church: WOMAN kneels with hands folded and turns her peaceful face toward an open side door where dawn light pours across the stones.",
  2073 => "Inside a simple limestone house in Bethlehem: MARY gently holds BABY forward with tender devotion while MAGI kneel lower in the frame, looking at the child in wonder. Medium shot of Mary and the child.",
  2074 => "Dawn inside a simple stone home: WOMAN kneels by the window, hands folded, eyes lifted toward the brightening sky with serene gratitude. Wide shot with calm open space, a large flat antique gold sun disc rising."
}.freeze

def leonardo_post(body)
  uri = URI(LeonardoClient::GENERATION_ENDPOINT)
  req = Net::HTTP::Post.new(uri, "authorization" => "Bearer #{ENV['LEONARDO_KEY']}", "content-type" => "application/json", "accept" => "application/json")
  req.body = body.to_json
  Net::HTTP.start(uri.host, uri.port, use_ssl: true) { |h| h.request(req) }
end

def draw(prompt, style_ids)
  body = { modelId: PHOENIX, prompt: prompt, width: 768, height: 1376, num_images: 1, alchemy: true, contrast: 3.5,
           controlnets: style_ids.map { |id| { initImageId: id, initImageType: "UPLOADED", preprocessorId: STYLE_REFERENCE, strengthType: "High" } } }
  res = nil
  5.times do |attempt|
    res = leonardo_post(body)
    break if res.code == "200"
    sleep 15 * (attempt + 1)
  end
  gen = JSON.parse(res.body).dig("sdGenerationJob", "generationId") or raise "Leonardo #{res.code}: #{res.body[0, 200]}"
  60.times do
    sleep 8
    data = LeonardoClient.send(:generation_status_payload, LeonardoClient.check_asset_generation_status(gen))
    status = LeonardoClient.send(:generation_status_value, data)
    return LeonardoClient.send(:generation_image_url, LeonardoClient.send(:generation_first_image, data)) if status == "COMPLETE"
    raise "generation #{gen} failed" if status == "FAILED"
  end
  raise "generation #{gen} timed out"
end

story = Story.find(ARGV.first)
backup = Rails.root.join("content_plans/palette-test/backup-story-#{story.id}-images.json")

if ENV["RESTORE"]
  JSON.parse(File.read(backup)).each do |id, images|
    scene = story.scenes.find(id)
    scene.update!(images_data: images)
    scene.rebuild_slideshow_video!
  end
  puts "restored the anime pictures of story #{story.id}; the video is rebuilding"
  exit
end

File.write(backup, JSON.pretty_generate(story.scenes.order(:id).to_h { |s| [ s.id, s.images_data ] })) unless File.exist?(backup)
style_ids = Dir[Rails.root.join("content_plans/palette-test/style-refs/palette/lockscreen-*.jpg")].sort.map { |path| LeonardoClient.upload_init_image(path) }
sleep 5 # let the uploads reach the CDN

only = ENV["ONLY"].to_s.split(",").map(&:to_i)
story.scenes.order(:id).each do |scene|
  next if only.any? && !only.include?(scene.id)
  text = SCENES.fetch(scene.id).gsub(/\b(#{LOOKS.keys.join('|')})\b/) { LOOKS[Regexp.last_match(1)] }
  prompt = "#{INK} #{text} #{COLORS}"
  url = draw(prompt, style_ids)
  scene.update!(images_data: [ { "api" => "v1-phoenix-style-reference", "prompt" => prompt, "static_url" => url } ], image_reviews: [])
  puts "DRAWN #{scene.id} #{url}"
end

story.scenes.order(:id).each do |scene|
  next if only.any? && !only.include?(scene.id)
  scene.rebuild_slideshow_video!
end
puts "REBUILDING story #{story.id}"
