# Tries Leonardo's Style Reference image guidance (v1 controlnets) on a few
# models with one of the lock-screen style crops, printing each answer.
#   bin/rails runner content_plans/palette-test/style_ref_probe.rb
require "net/http"
ref = LeonardoClient.upload_init_image(Rails.root.join("content_plans/palette-test/style-refs/lockscreen-2.jpg").to_s)
TRIES = [
  [ "lucid-origin/67", "7b592283-e8a7-4c5a-9ba6-d18c31f258b9", 67 ],
  [ "phoenix/166",     "de7d3faf-762f-48e0-b3b7-9d0ac3a3fcf3", 166 ],
  [ "flux-dev/299",    "b2614463-296c-462a-9586-aafdb8f00e36", 299 ]
]
TRIES.each do |label, model, pre|
  body = { modelId: model, prompt: "test: a fisherman sitting on a rock by the sea", width: 768, height: 1376, num_images: 1,
           controlnets: [ { initImageId: ref, initImageType: "UPLOADED", preprocessorId: pre, strengthType: "High" } ] }
  uri = URI(LeonardoClient::GENERATION_ENDPOINT)
  req = Net::HTTP::Post.new(uri, "authorization" => "Bearer #{ENV['LEONARDO_KEY']}", "content-type" => "application/json", "accept" => "application/json")
  req.body = body.to_json
  res = Net::HTTP.start(uri.host, uri.port, use_ssl: true) { |h| h.request(req) }
  puts "#{label}: #{res.code} #{res.body[0, 300]}"
  break if res.code == "200"
end
