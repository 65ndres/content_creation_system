# One scene on Leonardo Phoenix with Style Reference image guidance: the
# lock-screen crops give the drawing style, the prompt gives scene and palette.
#   bin/rails runner content_plans/palette-test/stills_styleref.rb
require "net/http"
PHOENIX = "de7d3faf-762f-48e0-b3b7-9d0ac3a3fcf3"
STYLE_REFERENCE = 166
INK = "Hand-inked comic illustration with fine black contour lines, solid black ink shadows in hair and cloth folds, sparse fine hatching, and flat screen-print color fills."
COLORS = "Colors only: dusty steel blue sky, deep teal sea, slate teal rocks, antique gold sun and sand, pale gold light, copper and leather brown wood and cloth, bone white, ash gray, black ink. No pink, peach, purple, lavender, red, green, yellow, or bright blue. Vertical, no text."
JESUS = "Jesus, a man of about thirty with long wavy brown hair and a full brown beard, in a long bone white tunic to his ankles and a copper mantle, barefoot or in leather sandals"
PETER = "Peter, a broad-shouldered fisherman of about fifty with curly gray-white hair and a full gray-white beard, in a steel blue tunic and a leather brown cloak"
PROMPTS = {
  "fire" => "#{INK} Dawn on the beach of the Sea of Galilee: #{JESUS}, sits beside a small charcoal fire with fish and bread on the coals and looks at #{PETER}, who sits across the fire with his head lowered, listening. Medium shot of both men, the fire's copper glow on their faces, the deep teal sea and boats behind them, a large flat antique gold sun disc rising over dark rocky hills. #{COLORS}"
}
prompt = PROMPTS[ENV["SCENE"]] || <<~TEXT.squish
  Hand-inked comic illustration with fine black contour lines, solid black ink shadows in hair and cloth folds, sparse
  fine hatching, and flat screen-print color fills. Dawn on the Sea of Galilee: Jesus, a man of about thirty with long
  wavy brown hair and a full brown beard, in a bone white tunic and a copper mantle, stands small on the sandy shore and
  calls out with one raised hand. Out on the water, a wooden fishing boat with tired fishermen; Peter, a broad-shouldered
  fisherman of about fifty with curly gray-white hair and a full gray-white beard, in a steel blue tunic and leather
  brown cloak, turns to look. A large flat antique gold sun disc low over dark rocky hills. Colors only: dusty steel
  blue sky, deep teal sea, slate teal rocks, antique gold sun and sand, pale gold light on the water, copper and
  leather brown wood and cloth, bone white, ash gray, black ink. No pink, purple, lavender, red, green, or bright blue.
  Vertical, no text.
TEXT
refs = Dir[Rails.root.join("content_plans/palette-test/style-refs", ENV.fetch("REF_DIR", "."), "lockscreen-*.jpg")].sort.first(ENV.fetch("REFS", "4").to_i)
ids = refs.map { |path| LeonardoClient.upload_init_image(path) }
sleep 5 # let the uploads reach the CDN
body = { modelId: PHOENIX, prompt: prompt, width: 768, height: 1376, num_images: 1, alchemy: true, contrast: 3.5,
         controlnets: ids.map { |id| { initImageId: id, initImageType: "UPLOADED", preprocessorId: STYLE_REFERENCE, strengthType: ENV.fetch("STRENGTH", "High") } } }
uri = URI(LeonardoClient::GENERATION_ENDPOINT)
req = Net::HTTP::Post.new(uri, "authorization" => "Bearer #{ENV['LEONARDO_KEY']}", "content-type" => "application/json", "accept" => "application/json")
req.body = body.to_json
res = Net::HTTP.start(uri.host, uri.port, use_ssl: true) { |h| h.request(req) }
gen = JSON.parse(res.body).dig("sdGenerationJob", "generationId") or abort("RESULT error #{res.code} #{res.body[0, 300]}")
60.times do
  sleep 8
  data = LeonardoClient.send(:generation_status_payload, LeonardoClient.check_asset_generation_status(gen))
  status = LeonardoClient.send(:generation_status_value, data)
  next unless %w[COMPLETE FAILED].include?(status)
  puts "RESULT #{status == 'COMPLETE' ? LeonardoClient.send(:generation_image_url, LeonardoClient.send(:generation_first_image, data)) : 'FAILED'}"
  break
end
