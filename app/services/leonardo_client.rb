require "uri"
require "net/http"

class LeonardoClient
  GENERATION_ENDPOINT       = "https://cloud.leonardo.ai/api/rest/v1/generations"
  MOTION_ENDPOINT           = "https://cloud.leonardo.ai/api/rest/v1/generations-motion-svd"
  V2_GENERATION_ENDPOINT    = "https://cloud.leonardo.ai/api/rest/v2/generations"
  VIDEO_GENERATION_ENDPOINT = V2_GENERATION_ENDPOINT
  # See https://docs.leonardo.ai/docs/hailuo-23 — model slug, mode, duration, and width/height are strict.
  HAILUO_VIDEO_MODEL      = "hailuo-2_3"
  DEFAULT_HAILUO_DURATION = 6 # 1080p allows 6s only; 768p allows 6 or 10
  MAX_HAILUO_PROMPT_LENGTH = 1500
  MAX_NANO_BANANA_PROMPT_LENGTH = 9999
  # See https://docs.leonardo.ai/docs/wan-26 — text-to-video, duration 5/10/15, 9:16 720x1280.
  WAN_VIDEO_MODEL         = "wan-2.6"
  DEFAULT_WAN_DURATION    = 5
  LONG_WAN_DURATION       = 10
  # Narration runs about 16 characters a second; past this a 5s clip would freeze on its
  # last frame, so the scene gets a 10s clip (the editor cuts it to the voiceover).
  WAN_LONG_SCENE_CHARS    = 75
  WAN_WIDTH               = 720
  WAN_HEIGHT              = 1280
  # Lucid Origin — current getting-started default. See https://docs.leonardo.ai/docs/getting-started
  LUCID_ORIGIN_MODEL_ID   = "7b592283-e8a7-4c5a-9ba6-d18c31f258b9"
  DYNAMIC_STYLE_UUID      = "111dc692-d470-4eec-b791-3475abac4c46"
  DEFAULT_IMAGE_MODEL     = "lucid"
  NANO_BANANA_2_MODEL     = "nano-banana-2"
  # Scene images at 2K (https://docs.leonardo.ai/docs/nano-banana-2), in the
  # story type's orientation: 9:16 reels fill the phone screen on TikTok and
  # Instagram, 16:9 fills a landscape video, and both stay sharp after being
  # scaled down to the output size. Each pair must match the docs table
  # exactly or the model silently falls back to 1:1.
  NANO_BANANA_2_SIZES     = {
    portrait:  [ 1536, 2752 ], # 9:16
    landscape: [ 2752, 1536 ], # 16:9
    square:    [ 2048, 2048 ]  # 1:1
  }.freeze
  # 9:16 at 1K (https://docs.leonardo.ai/docs/nano-banana-2); close to Wan's 720x1280.
  NANO_BANANA_2_FRAME_WIDTH  = 768
  NANO_BANANA_2_FRAME_HEIGHT = 1376
  MAX_NANO_BANANA_REFERENCES = 6
  START_FRAME_SKIPPED        = "SKIPPED"
  INIT_IMAGE_ENDPOINT        = "https://cloud.leonardo.ai/api/rest/v1/init-image"
  IMAGE_MODEL_ALIASES     = {
    "lucid"          => DEFAULT_IMAGE_MODEL,
    "lucid-origin"   => DEFAULT_IMAGE_MODEL,
    "nano-banana-2"  => NANO_BANANA_2_MODEL
  }.freeze
  VIDEO_MODEL_ALIASES     = {
    "wan-2.6" => WAN_VIDEO_MODEL,
    "wan-26"  => WAN_VIDEO_MODEL
  }.freeze
  IMAGE_MODEL_CHOICES     = [
    [ DEFAULT_IMAGE_MODEL, "Lucid Origin" ],
    [ NANO_BANANA_2_MODEL, "Nano Banana 2" ]
  ].freeze
  VIDEO_MODEL_CHOICES     = [
    [ WAN_VIDEO_MODEL, "Wan 2.6" ]
  ].freeze
  MAX_PROMPT_REWRITES = 3
  # Appended to every image prompt. Image models tend to draw palettes as
  # swatch strips and wrap illustrations in a white margin or panel frame.
  FULL_BLEED_SUFFIX = "Full-bleed illustration that fills the entire canvas edge to edge: no border, no frame, " \
                      "no white margin, no panel outline. Do not draw color swatches, a palette chart, or color labels."
  # Appended to every image prompt that could show a baby or small child. The
  # Promesas style lines mention "Jesus's hair and beard", and image models
  # then draw the infant Jesus in the manger with an adult's beard, even when
  # the prompt asks for a newborn or does not mention the baby at all.
  BABY_PROMPT_PATTERN = /\b(?:bab(?:y|ies|e)|infants?|newborns?|manger|crib|cradle|nativity|swaddl\w*|child(?:ren)?|toddlers?)\b/i
  BABY_FACE_SUFFIX = "Every baby and small child shown, including the infant Jesus in a manger, is plainly a baby or child: " \
                     "a small round smooth face with no beard, no mustache, and no stubble. Only grown men have beards."
  DEFAULT_PROMPT_REWRITE_INSTRUCTION = "make this scene less violent, and remove blood"

  def self.normalize_image_model(model)
    return DEFAULT_IMAGE_MODEL if model.blank?

    key = model.to_s.strip.downcase.tr("_", "-")
    IMAGE_MODEL_ALIASES.fetch(key) do
      raise ArgumentError, "Unknown image generation model #{model.inspect}. Expected lucid or nano-banana-2."
    end
  end

  def self.normalize_video_model(model)
    return if model.blank?

    key = model.to_s.strip.downcase.tr("_", "-")
    VIDEO_MODEL_ALIASES.fetch(key) do
      raise ArgumentError, "Unknown video generation model #{model.inspect}. Expected wan-2.6."
    end
  end

  def self.generate_scene_images(scene)
    story      = scene.story
    story_type = story.story_type
    model      = normalize_image_model(story.image_generation_model)
    api        = image_model_api(model)
    endpoint   = image_generation_endpoint(model)

    rate_limited = false
    out_of_credits = false

    StoryJsonNormalizer.normalize_ai_image_prompts(scene.ai_image_prompt).each_with_index do |prompt, i|
      # Already submitted on an earlier attempt (e.g. before a rate limit).
      next if scene.images_data[i].is_a?(Hash) && scene.images_data[i]["leonardo_image_gen_id"].present?

      begin
        prompt, references = with_cast_references(prompt, story, model)
        payload  = image_generation_payload(model, prompt, story_type, seed: story.image_generation_seed, references: references)
        response = generate_asset(payload, endpoint)
        Rails.logger.info("Leonardo generate_scene_images scene=#{scene.id} model=#{model} response=#{response.inspect&.slice(0, 500)}")

        # Too many pending generations is not a content problem: retry the
        # same prompts later instead of rewriting them.
        if rate_limited_response?(response)
          rate_limited = true
          break
        end
        if out_of_credits_response?(response)
          out_of_credits = true
          break
        end

        generation_id = extract_generation_id(response)
        if generation_id.present?
          scene.images_data_will_change!
          scene.images_data << { "leonardo_image_gen_id" => generation_id, "api" => api }
        else
          Rails.logger.error("Leonardo generate_scene_images scene=#{scene.id}: missing generationId #{response.inspect&.slice(0, 500)}")
        end
      rescue => e
        Rails.logger.error("Leonardo generate_scene_images scene=#{scene.id}: #{e.message}")
        scene.save
        Rails.logger.error("ERROR generation images from Leonardo scene=#{scene.id}")
      end
    end

    scene.save
    if rate_limited
      Rails.logger.warn("Leonardo generate_scene_images scene=#{scene.id}: rate limited, retrying later")
      CreateSceneImagesJob.set(wait: (2 + rand()).round(2).minutes).perform_later(scene)
    elsif out_of_credits
      log_out_of_credits(scene)
    elsif scene.images_data.any? { |image_data| image_data["leonardo_image_gen_id"].present? }
      CheckSceneImagesGenerationStatusJob.set(wait: (2 + rand()).round(2).minutes).perform_later(scene)
    elsif rewrite_blocked_scene_prompts(scene)
      Rails.logger.info("Leonardo generate_scene_images scene=#{scene.id}: rewrote prompts after Leonardo rejected them")
    else
      Rails.logger.error("Leonardo generate_scene_images scene=#{scene.id}: no generation ids stored")
    end
  end

  def self.generate_character_seed_image(story)
    characters = StoryJsonNormalizer.seed_characters(story.characters, story.text)
    if characters.blank?
      Rails.logger.info("Leonardo generate_character_seed_image story=#{story.id}: no characters, skipping")
      CreateStoryScenesJob.perform_later(story)
      return
    end

    Rails.logger.info("Leonardo generate_character_seed_image story=#{story.id} characters=#{characters.map { |c| c['name'] }.join(', ')}")
    model    = normalize_image_model(story.image_generation_model)
    endpoint = image_generation_endpoint(model)
    payload  = image_generation_payload(model, build_character_seed_prompt(characters, story.story_type), story.story_type)
    response = generate_asset(payload, endpoint)
    Rails.logger.info("Leonardo generate_character_seed_image story=#{story.id} model=#{model} response=#{response.inspect&.slice(0, 500)}")

    generation_id = extract_generation_id(response)
    if generation_id.present?
      CheckCharacterSeedGenerationStatusJob.set(wait: (2 + rand()).round(2).minutes).perform_later(story, generation_id)
    else
      Rails.logger.error("Leonardo generate_character_seed_image story=#{story.id}: missing generationId #{response.inspect&.slice(0, 500)}")
      CreateStoryScenesJob.perform_later(story)
    end
  rescue => e
    Rails.logger.error("Leonardo generate_character_seed_image story=#{story.id}: #{e.message}")
    CreateStoryScenesJob.perform_later(story)
  end

  def self.check_character_seed_generation_status(story, generation_id)
    data    = check_asset_generation_status(generation_id)
    payload = generation_status_payload(data)
    status  = generation_status_value(payload)
    Rails.logger.info("Leonardo character seed status story=#{story.id} gen_id=#{generation_id} status=#{status} seed=#{payload['seed'].inspect}")

    if status == "FAILED"
      Rails.logger.error("Leonardo character seed generation failed for story #{story.id} gen_id=#{generation_id}")
      CreateStoryScenesJob.perform_later(story)
      return
    end

    if status == "COMPLETE"
      first_image = generation_first_image(payload)
      image_url = generation_image_url(first_image)
      seed = payload["seed"]
      attrs = {}
      attrs[:image_generation_seed] = seed.to_s if seed.present?
      attrs[:character_seed_image_url] = image_url if image_url.present?
      # The image id lets later generations use the seed as an image reference.
      attrs[:character_seed_image_id] = first_image["id"].to_s if first_image.is_a?(Hash) && first_image["id"].present?
      if attrs.any?
        story.update!(attrs)
        Rails.logger.info(
          "Leonardo character seed stored story=#{story.id} seed=#{story.image_generation_seed} image=#{story.character_seed_image_url}"
        )
      else
        Rails.logger.error("Leonardo character seed missing for story #{story.id} gen_id=#{generation_id}")
      end
      CreateStoryScenesJob.perform_later(story)
      return
    end

    CheckCharacterSeedGenerationStatusJob.set(wait: (1 + rand()).round(2).minutes).perform_later(story, generation_id)
  end

  def self.check_asset_generation_status(gen_id, api: "v1")
    # Create can be v1 or v2; status is only exposed on GET /v1/generations/{id}.
    endpoint = "#{GENERATION_ENDPOINT}/#{gen_id}"
    headers = { "authorization" => "Bearer #{ENV['LEONARDO_KEY']}", "Accept" => "application/json" }
    response = HTTParty.get(endpoint, headers: headers)
    log_http_call("GET", endpoint, response: response)
    response
  end

  def self.check_scene_images_generation_status(scene)
    pending = false

    scene.images_data.each do |image_data|
      next if image_data["static_url"].present?

      gen_id      = image_data["leonardo_image_gen_id"]
      data        = check_asset_generation_status(gen_id)
      payload     = generation_status_payload(data)
      status      = generation_status_value(payload)
      first_image = generation_first_image(payload)

      if generation_blocked?(status, payload, first_image)
        if rewrite_blocked_scene_prompts(scene)
          return
        end

        if status == "FAILED"
          Rails.logger.error("Leonardo image generation failed for scene #{scene.id} gen_id=#{gen_id}")
          next
        end
      end

      if status == "COMPLETE" && first_image.present?
        scene.images_data_will_change!
        image_data.merge!(
          "static_url"  => first_image["url"] || first_image["src"],
          "prompt"      => payload["prompt"],
          "leonardo_id" => first_image["id"]
        )
      else
        pending = true
        CheckSceneImagesGenerationStatusJob.set(wait: (1 + rand()).round(2).minutes).perform_later(scene)
        break
      end
    end

    scene.save
    return if pending

    if scene.has_generated_stills? && scene.video_url.blank? && scene.video_gen_id.blank?
      # A second look at the images before they become the scene's video.
      ReviewSceneImagesJob.perform_later(scene)
    elsif scene.video_url.blank? && scene.video_gen_id.blank?
      Rails.logger.error("Leonardo check_scene_images_generation_status scene=#{scene.id}: no stills to build video")
      scene.story.fail_in_queue!("Scene ##{scene.id}: Leonardo made no images")
    end
  end

  # def self.check_scene_motion_images_generation_status(scene)
  #   scene.images_data.each do |image_data|
  #     gen_id = image_data["leonardo_motion_image_gen_id"]
  #     data   = check_asset_generation_status(gen_id)

  #     Rails.logger.info("Leonardo check_scene_motion_images scene=#{scene.id} response=#{data.inspect&.slice(0, 500)}")

  #     if data["generations_by_pk"].present? && data["generations_by_pk"]["status"] == "COMPLETE"
  #       image_data.merge!({"motion_url": data["generations_by_pk"]["generated_images"][0]["motionMP4URL"]})
  #     else
  #       CheckSceneMotionImagesGenerationStatusJob.set(wait: (2 + rand()).round(2).minutes).perform_later(scene)
  #     end
  #   end
  #   scene.save
  # end

  def self.check_leonardo_scene_video_generation_status(scene)
    gen_id = scene.leonardo_video_gen_id
    return if gen_id.blank?

    data    = check_asset_generation_status(gen_id)
    payload = generation_status_payload(data)
    status  = generation_status_value(payload)
    first_image = generation_first_image(payload)
    video_url = generation_video_url(payload)
    Rails.logger.info("Leonardo scene video status scene=#{scene.id} gen_id=#{gen_id} status=#{status} video_url=#{video_url.present?}")

    if video_url.present?
      assign_scene_video_url(scene, video_url)
      return
    end

    if status == "FAILED" || generation_blocked?(status, payload, first_image)
      if rewrite_blocked_scene_prompts(scene)
        return
      end

      Rails.logger.error("Leonardo video generation failed for scene #{scene.id} gen_id=#{gen_id}")
      scene.story.fail_in_queue!("Scene ##{scene.id}: Leonardo video failed")
      return
    end

    if status != "COMPLETE"
      CheckLeonardoSceneVideoGenerationStatusJob.set(wait: (1 + rand()).round(2).minutes).perform_later(scene)
      return
    end

    Rails.logger.warn("Leonardo video generation complete but missing URL scene=#{scene.id} gen_id=#{gen_id}, polling again")
    CheckLeonardoSceneVideoGenerationStatusJob.set(wait: (1 + rand()).round(2).minutes).perform_later(scene)
  end

  def self.assign_scene_video_url(scene, video_url)
    scene.leonardo_video_url = video_url
    if scene.video_url.blank? || scene.video_url.to_s.match?(/\Ahttps?:\/\//i)
      scene.video_url = video_url
    end
    scene.save
  end
  private_class_method :assign_scene_video_url

  def self.generate_asset(payload, endpoint = GENERATION_ENDPOINT)
    begin
      headers                   = {}
      headers["Accept"]        = "application/json"
      headers["Content-Type"]  = "application/json"
      headers["authorization"] = "Bearer #{ENV['LEONARDO_KEY']}"

      options             = {}
      options[:"headers"] = headers
      options[:"body"]    = payload.to_json

      response = HTTParty.post(endpoint, options)
      log_http_call("POST", endpoint, body: payload, response: response)
      response
    rescue => e
      Rails.logger.error("Leonardo POST #{endpoint} body=#{payload.to_json} error=#{e.message}")
    end
  end

  def self.generate_video(body_hash)
    begin
      headers                  = {}
      headers["Accept"]        = "application/json"
      headers["Content-Type"]  = "application/json"
      headers["authorization"] = "Bearer #{ENV['LEONARDO_KEY']}"

      options             = {}
      options[:"headers"] = headers
      options[:"body"]   = body_hash.to_json

      response = HTTParty.post(VIDEO_GENERATION_ENDPOINT, options)
      log_http_call("POST", VIDEO_GENERATION_ENDPOINT, body: body_hash, response: response)
      response
    rescue => e
      Rails.logger.error("Leonardo POST #{VIDEO_GENERATION_ENDPOINT} body=#{body_hash.to_json} error=#{e.message}")
    end
  end

  def self.generate_scene_video(scene)
    if scene.leonardo_video_url.present? || scene.video_url.present?
      Rails.logger.warn("generate_scene_video skipped scene=#{scene.id}: video already present")
      return
    end

    if scene.leonardo_video_gen_id.present?
      CheckLeonardoSceneVideoGenerationStatusJob.perform_later(scene)
      return
    end

    return if prepare_scene_start_frame(scene) == :pending

    payload  = wan_video_payload(scene)
    response = generate_video(payload)

    if rate_limited_response?(response)
      Rails.logger.warn("Leonardo generate_scene_video scene=#{scene.id}: rate limited, retrying later")
      LeonardoCreateSceneVideoJob.set(wait: (2 + rand()).round(2).minutes).perform_later(scene)
      return
    end
    return log_out_of_credits(scene) if out_of_credits_response?(response)

    generation_id = extract_generation_id(response)
    if generation_id.present?
      scene.leonardo_video_gen_id = generation_id
      scene.save
      CheckLeonardoSceneVideoGenerationStatusJob.set(wait: (1 + rand()).round(2).minutes).perform_later(scene)
    elsif rewrite_blocked_scene_prompts(scene)
      Rails.logger.info("Leonardo generate_scene_video scene=#{scene.id}: rewrote prompts after Leonardo rejected them")
    else
      Rails.logger.error("Leonardo generate_scene_video scene=#{scene.id}: missing generationId #{response.inspect&.slice(0, 500)}")
    end
  end

  # Wan 2.6 takes one start_frame image and no references, so the character seed
  # (and brand art) reaches the video through a Nano Banana 2 first frame.
  # Returns :ready when the video can be requested now, :pending while a frame is generating.
  def self.prepare_scene_start_frame(scene)
    return :ready if scene.start_frame_image_id.present? || scene.start_frame_image_type == START_FRAME_SKIPPED

    if scene.start_frame_gen_id.present?
      CheckSceneStartFrameStatusJob.perform_later(scene)
      return :pending
    end

    story = scene.story
    end_card_id = story.story_type.brand_assets.to_h["end_card_id"].presence
    if end_card_id && brand_end_card_scene?(scene)
      scene.update!(start_frame_image_id: end_card_id, start_frame_image_type: "UPLOADED")
      return :ready
    end

    references = start_frame_references(scene)
    return :ready if references.blank?

    payload  = start_frame_payload(scene, references)
    response = generate_asset(payload, V2_GENERATION_ENDPOINT)

    if rate_limited_response?(response)
      Rails.logger.warn("Leonardo start frame scene=#{scene.id}: rate limited, retrying later")
      LeonardoCreateSceneVideoJob.set(wait: (2 + rand()).round(2).minutes).perform_later(scene)
      return :pending
    end
    if out_of_credits_response?(response)
      log_out_of_credits(scene)
      return :pending
    end

    generation_id = extract_generation_id(response)
    if generation_id.blank?
      Rails.logger.error("Leonardo start frame scene=#{scene.id}: missing generationId, using text-to-video #{response.inspect&.slice(0, 500)}")
      scene.update!(start_frame_image_type: START_FRAME_SKIPPED)
      return :ready
    end

    scene.update!(start_frame_gen_id: generation_id)
    CheckSceneStartFrameStatusJob.set(wait: (1 + rand()).round(2).minutes).perform_later(scene)
    :pending
  end
  private_class_method :prepare_scene_start_frame

  def self.check_scene_start_frame_status(scene)
    gen_id = scene.start_frame_gen_id
    return if gen_id.blank? || scene.start_frame_image_id.present?

    payload     = generation_status_payload(check_asset_generation_status(gen_id))
    status      = generation_status_value(payload)
    first_image = generation_first_image(payload)
    Rails.logger.info("Leonardo start frame status scene=#{scene.id} gen_id=#{gen_id} status=#{status}")

    if status == "COMPLETE" && first_image.is_a?(Hash) && first_image["id"].present?
      scene.update!(start_frame_image_id: first_image["id"].to_s, start_frame_image_type: "GENERATED")
      LeonardoCreateSceneVideoJob.perform_later(scene)
    elsif status == "FAILED" || generation_blocked?(status, payload, first_image)
      Rails.logger.error("Leonardo start frame failed scene=#{scene.id} gen_id=#{gen_id}, using text-to-video")
      scene.update!(start_frame_gen_id: nil, start_frame_image_type: START_FRAME_SKIPPED)
      LeonardoCreateSceneVideoJob.perform_later(scene)
    else
      CheckSceneStartFrameStatusJob.set(wait: (1 + rand()).round(2).minutes).perform_later(scene)
    end
  end

  # The character seed always guides the frame; brand art joins when the
  # narration names the brand (story type brand_assets keywords).
  def self.start_frame_references(scene)
    references = []
    seed_id = scene.story.character_seed_image_id.presence
    references << { "image" => { "id" => seed_id, "type" => "GENERATED" }, "strength" => "HIGH" } if seed_id

    if brand_scene?(scene)
      Array(scene.story.story_type.brand_assets.to_h["references"]).each do |asset|
        id = asset.to_h["id"].presence
        references << { "image" => { "id" => id, "type" => "UPLOADED" }, "strength" => "MID" } if id
      end
    end

    references.first(MAX_NANO_BANANA_REFERENCES)
  end
  private_class_method :start_frame_references

  def self.start_frame_payload(scene, references)
    prompt = "First frame of a video scene. #{build_scene_video_prompt(scene)}"
    if references.any? { |ref| ref.dig("image", "type") == "UPLOADED" }
      prompt += "\n\nMatch the unicorn and the night-sky colors of the brand reference images."
    end

    parameters = {
      "width"          => NANO_BANANA_2_FRAME_WIDTH,
      "height"         => NANO_BANANA_2_FRAME_HEIGHT,
      "prompt"         => finalize_image_prompt(prompt, MAX_NANO_BANANA_PROMPT_LENGTH),
      "quantity"       => 1,
      "prompt_enhance" => "OFF",
      "guidances"      => { "image_reference" => references }
    }
    seed_value = integer_seed(scene.story.image_generation_seed)
    parameters["seed"] = seed_value if seed_value

    { "model" => NANO_BANANA_2_MODEL, "parameters" => parameters, "public" => false }
  end
  private_class_method :start_frame_payload

  def self.brand_scene?(scene)
    keywords = Array(scene.story.story_type.brand_assets.to_h["keywords"]).map(&:to_s).reject(&:blank?)
    keywords.any? { |keyword| scene.text.to_s.downcase.include?(keyword.downcase) }
  end
  private_class_method :brand_scene?

  # The end card is the story's last scene, and it must name the brand.
  def self.brand_end_card_scene?(scene)
    brand_scene?(scene) && scene.story.scenes.maximum(:id) == scene.id
  end
  private_class_method :brand_end_card_scene?

  # Uploads a local image (POST /v1/init-image, then the presigned S3 form) and
  # returns its Leonardo id, usable as an UPLOADED image reference or start frame.
  def self.upload_init_image(path)
    extension = File.extname(path).delete(".").downcase
    extension = "jpg" if extension == "jpeg"
    response = HTTParty.post(
      INIT_IMAGE_ENDPOINT,
      headers: {
        "Accept" => "application/json",
        "Content-Type" => "application/json",
        "authorization" => "Bearer #{ENV['LEONARDO_KEY']}"
      },
      body: { "extension" => extension }.to_json
    )
    upload = leonardo_parsed(response).to_h["uploadInitImage"].to_h
    raise "Leonardo init-image failed: #{response.body.to_s.slice(0, 300)}" if upload["url"].blank? || upload["id"].blank?

    fields = upload["fields"].is_a?(String) ? JSON.parse(upload["fields"]) : upload["fields"].to_h
    File.open(path, "rb") do |file|
      # No Authorization header here: S3 rejects it.
      s3 = HTTParty.post(upload["url"], body: fields.merge("file" => file), multipart: true)
      raise "Leonardo image upload failed (#{s3.code}): #{s3.body.to_s.slice(0, 300)}" unless s3.success?
    end

    upload["id"]
  end

  def self.build_scene_video_prompt(scene)
    base_prompt = StoryJsonNormalizer.normalize_ai_image_prompts(scene.ai_image_prompt).first.to_s

    characters  = StoryJsonNormalizer.filter_characters_in_text(
      scene.story.characters,
      base_prompt,
      scene.text
    )
    characters = characters.reject { |character| description_embedded_in_prompt?(base_prompt, character["physical_description"]) }
    return truncate_hailuo_prompt(base_prompt) if characters.blank?

    character_block = scene_character_block(characters)
    # Text-to-video has no seed image to lean on, so the cast must survive the length
    # limit: trim the scene description instead of the character reference.
    room = MAX_HAILUO_PROMPT_LENGTH - character_block.length - 2
    if room < 200
      character_block = truncate_prompt(character_block, MAX_HAILUO_PROMPT_LENGTH - 202)
      room = 200
    end

    "#{truncate_prompt(base_prompt, room)}\n\n#{character_block}"
  end
  private_class_method :build_scene_video_prompt

  def self.scene_character_block(characters)
    character_lines = characters.map do |character|
      "- #{character['name']}: #{character['physical_description']}"
    end

    <<~PROMPT.strip
      Character reference — use these exact physical descriptions for any character visible in this scene:
      #{character_lines.join("\n")}

      Ensure each character in the video matches their physical description above.
    PROMPT
  end
  private_class_method :scene_character_block

  def self.scene_generation_prompt(scene)
    if scene.story.leonardo_direct_video?
      build_scene_video_prompt(scene)
    else
      StoryJsonNormalizer.normalize_ai_image_prompts(scene.ai_image_prompt).join("\n\n")
    end
  end

  def self.description_embedded_in_prompt?(base_prompt, description)
    snippet = description.to_s.strip.slice(0, 80)
    return false if snippet.length < 40

    base_prompt.downcase.include?(snippet.downcase)
  end
  private_class_method :description_embedded_in_prompt?

  def self.truncate_hailuo_prompt(prompt)
    truncate_prompt(prompt, MAX_HAILUO_PROMPT_LENGTH)
  end
  private_class_method :truncate_hailuo_prompt

  def self.log_http_call(method, endpoint, body: nil, response: nil)
    parts = [ "Leonardo #{method} #{endpoint}" ]
    parts << "body=#{body.to_json}" if body
    if response
      status = response.respond_to?(:code) ? response.code : nil
      parsed = response.respond_to?(:parsed_response) ? response.parsed_response : response
      parts << "status=#{status}"
      parts << "response=#{parsed.inspect}"
    end
    Rails.logger.info(parts.join(" "))
  end
  private_class_method :log_http_call

  def self.truncate_prompt(prompt, max_length)
    return prompt if prompt.length <= max_length

    Rails.logger.warn("Leonardo prompt truncated from #{prompt.length} to #{max_length} characters")
    truncated = prompt.slice(0, max_length)
    truncated.sub(/\s+\S*\z/, "").strip
  end
  private_class_method :truncate_prompt

  def self.image_model_api(model)
    normalize_image_model(model) == NANO_BANANA_2_MODEL ? "v2" : "v1"
  end
  private_class_method :image_model_api

  def self.image_generation_endpoint(model)
    image_model_api(model) == "v2" ? V2_GENERATION_ENDPOINT : GENERATION_ENDPOINT
  end
  private_class_method :image_generation_endpoint

  # Hex codes are what make the model render the palette as swatches, so they
  # are stripped (also from prompts already stored on scenes).
  def self.finalize_image_prompt(prompt, max_length)
    body = prompt.to_s.gsub(/\s*#\h{6}\b/, "").strip
    suffix = body.match?(BABY_PROMPT_PATTERN) ? "#{BABY_FACE_SUFFIX} #{FULL_BLEED_SUFFIX}" : FULL_BLEED_SUFFIX
    body = truncate_prompt(body, max_length - suffix.length - 1)
    "#{body} #{suffix}"
  end
  private_class_method :finalize_image_prompt

  # Picks the Nano Banana 2 size matching the story type's image orientation
  # (portrait when the story type has no usable size).
  def self.nano_banana_2_size(story_type)
    width  = story_type&.image_width.to_i
    height = story_type&.image_height.to_i
    orientation = if width.positive? && height.positive? && width > height
      :landscape
    elsif width.positive? && width == height
      :square
    else
      :portrait
    end
    NANO_BANANA_2_SIZES.fetch(orientation)
  end
  private_class_method :nano_banana_2_size

  def self.image_generation_payload(model, prompt, story_type, seed: nil, references: [])
    model = normalize_image_model(model)
    seed_value = integer_seed(seed)
    if model == NANO_BANANA_2_MODEL
      width, height = nano_banana_2_size(story_type)
      parameters = {
        "width"          => width,
        "height"         => height,
        "prompt"         => finalize_image_prompt(prompt, MAX_NANO_BANANA_PROMPT_LENGTH),
        "quantity"       => 1,
        "style_ids"      => [ DYNAMIC_STYLE_UUID ],
        "prompt_enhance" => "OFF"
      }
      parameters["seed"] = seed_value if seed_value
      parameters["guidances"] = { "image_reference" => references } if references.present?
      {
        "model"      => NANO_BANANA_2_MODEL,
        "parameters" => parameters,
        "public"     => false
      }
    else
      payload = {
        "prompt"     => finalize_image_prompt(prompt, MAX_HAILUO_PROMPT_LENGTH),
        "modelId"    => LUCID_ORIGIN_MODEL_ID,
        "width"      => story_type.image_width,
        "height"     => story_type.image_height,
        "num_images" => 1,
        "contrast"   => 3.5,
        "alchemy"    => false,
        "styleUUID"  => DYNAMIC_STYLE_UUID,
        "public"     => false
      }
      payload["seed"] = seed_value if seed_value
      payload
    end
  end
  private_class_method :image_generation_payload

  def self.wan_video_payload(scene)
    parameters = {
      "prompt"   => build_scene_video_prompt(scene),
      "duration" => scene.text.to_s.strip.length > WAN_LONG_SCENE_CHARS ? LONG_WAN_DURATION : DEFAULT_WAN_DURATION,
      "width"    => WAN_WIDTH,
      "height"   => WAN_HEIGHT
    }
    seed_value = integer_seed(scene.story.image_generation_seed)
    parameters["seed"] = seed_value if seed_value
    if scene.start_frame_image_id.present?
      parameters["guidances"] = {
        "start_frame" => [ { "image" => { "id" => scene.start_frame_image_id, "type" => scene.start_frame_image_type.presence || "GENERATED" } } ]
      }
    end

    {
      "model"      => WAN_VIDEO_MODEL,
      "public"     => false,
      "parameters" => parameters
    }
  end
  private_class_method :wan_video_payload

  def self.integer_seed(seed)
    return if seed.blank?

    Integer(seed)
  rescue ArgumentError, TypeError
    Rails.logger.error("Leonardo invalid image generation seed #{seed.inspect}")
    nil
  end
  private_class_method :integer_seed

  # The shared cast members (CastMember) a scene prompt names, with portraits.
  # A story type with style examples keeps at least one reference slot for them.
  def self.scene_cast_members(scene_prompt, story)
    members = story.story_type.cast_members.select(&:portrait?)
    limit = MAX_NANO_BANANA_REFERENCES - (story.story_type.style_reference_ids.present? ? 1 : 0)
    CastMember.named_in(scene_prompt, members).first(limit)
  end

  STYLE_EXAMPLES_NOTE = "show only the drawing style, linework, and colors to copy: never copy their people, faces, " \
                        "poses, or places."

  # For Nano Banana 2, each shared cast member the prompt names sends their
  # portrait as an image reference, and the prompt says which reference is who;
  # the story type's style examples fill the slots left. Other models (no
  # references) get the fixed descriptions only.
  def self.with_cast_references(prompt, story, model)
    members = scene_cast_members(prompt, story)

    if model == NANO_BANANA_2_MODEL
      text = prompt
      references = members.map { |member| { "image" => { "id" => member.portrait_image_id, "type" => "GENERATED" }, "strength" => "HIGH" } }
      if members.any?
        lines = members.each_with_index.map { |member, i| "Reference image #{i + 1} is #{member.name}: #{member.look}" }
        text += "\n\nCharacters: draw each one below exactly like their reference image, with the same face, age, " \
                "hair, beard and clothes, in this scene's art style, pose and lighting. Use the reference images only for " \
                "these characters, never for their background or framing.\n#{lines.join("\n")}"
      end
      styles = style_references(story.story_type, MAX_NANO_BANANA_REFERENCES - references.size)
      if styles.any?
        first = references.size + 1
        last = references.size + styles.size
        span = first == last ? "Reference image #{first} is a style example: it shows" : "Reference images #{first} to #{last} are style examples: they show"
        text += "\n\n#{span} #{STYLE_EXAMPLES_NOTE}"
        references += styles
      end
      [ text, references ]
    elsif members.any?
      [ "#{prompt}\n\nCharacters: #{members.map { |member| "#{member.name}: #{member.look}" }.join(' ')}", [] ]
    else
      [ prompt, [] ]
    end
  end
  private_class_method :with_cast_references

  def self.style_references(story_type, slots)
    return [] if story_type.nil? || slots <= 0

    Array(story_type.style_reference_ids).first(slots).map { |id| { "image" => { "id" => id, "type" => "UPLOADED" }, "strength" => "HIGH" } }
  end
  private_class_method :style_references

  # The base portrait of a cast member: one clear figure on a plain background,
  # drawn in the style of the story types that use the cast.
  def self.cast_portrait_prompt(member)
    # The style without its prompt opener or its scenery (the portrait has a plain background).
    style = member.style_text.sub(/\ACreate .*?\.\.\.\s*/m, "").sub(/Hand-painted backgrounds[^.]*\.\s*/, "").strip.sub(/[.\s]+\z/, "")
    # A style shown by example images (the ink comic cast) is not anime.
    if member.style_reference_ids.present?
      count = [ member.style_reference_ids.size, MAX_NANO_BANANA_REFERENCES ].min
      span = count == 1 ? "Reference image 1 is a style example: it shows" : "Reference images 1 to #{count} are style examples: they show"
      return <<~PROMPT.squish
        Character design portrait of #{member.name}: #{member.look}.
        Clothing from the character's own time and place; for people of the Bible, ankle-length tunics and robes
        with simple leather sandals, never trousers, boots, or armor unless they are a soldier.
        One person only, standing, full figure from head to feet, facing the viewer with a calm, kind expression,
        both hands visible, on a plain flat pale gold background with nothing else.
        #{span} #{STYLE_EXAMPLES_NOTE} #{style.present? ? "#{style}." : ""} No text or labels.
      PROMPT
    end

    <<~PROMPT.squish
      Official anime character design reference of #{member.name}: #{member.look}.
      Drawn like a modern anime series character sheet: large expressive anime eyes, clean anime facial features.
      Clothing from the character's own time and place; for people of the Bible, ankle-length tunics and robes
      with simple leather sandals, never trousers, boots, or armor unless they are a soldier.
      One person only, standing, full figure from head to feet, facing the viewer with a calm natural expression,
      both hands visible. Plain soft light-gray background with nothing else in it, even soft lighting.
      No text, labels, names, captions, or logos anywhere in the image.
      #{style.present? ? "Art style: #{style}." : ""}
    PROMPT
  end

  def self.generate_cast_portrait(member)
    styles = Array(member.style_reference_ids).first(MAX_NANO_BANANA_REFERENCES)
                                             .map { |id| { "image" => { "id" => id, "type" => "UPLOADED" }, "strength" => "HIGH" } }
    payload = image_generation_payload(NANO_BANANA_2_MODEL, cast_portrait_prompt(member), nil, references: styles)
    response = generate_asset(payload, image_generation_endpoint(NANO_BANANA_2_MODEL))
    generation_id = extract_generation_id(response)
    unless generation_id
      Rails.logger.error("Leonardo cast portrait #{member.name}: missing generationId #{response.inspect&.slice(0, 500)}")
      return
    end

    member.update!(portrait_gen_id: generation_id)
    GenerateCastPortraitJob.set(wait: 1.minute).perform_later(member, generation_id)
  end

  def self.check_cast_portrait(member, generation_id)
    return unless member.portrait_gen_id == generation_id # a newer redraw replaced it

    payload = generation_status_payload(check_asset_generation_status(generation_id))
    status = generation_status_value(payload)
    image = generation_first_image(payload)
    if status == "COMPLETE" && image.is_a?(Hash) && image["id"].present?
      member.update!(portrait_image_id: image["id"].to_s, portrait_url: generation_image_url(image), portrait_gen_id: nil)
    elsif status == "FAILED"
      Rails.logger.error("Leonardo cast portrait #{member.name}: generation #{generation_id} failed")
      member.update!(portrait_gen_id: nil)
    else
      GenerateCastPortraitJob.set(wait: 30.seconds).perform_later(member, generation_id)
    end
  end

  def self.build_character_seed_prompt(characters, story_type)
    lines = characters.map do |character|
      "- #{character['name']}: #{character['physical_description']}"
    end
    style = story_type&.seed_visual_style.to_s.strip
    style_line = if style.present?
      "Visual style (match it exactly, same as every scene of this story): #{style.sub(/[.\s]+\z/, '')}.\n"
    else
      ""
    end

    <<~PROMPT.strip
      #{style_line}Character reference sheet drawn in that same art style, with a background that fits the style. Head-and-shoulders portraits of only these characters, cropped from the shoulders up, facing the camera. Focus on faces. Do not show the body below the shoulders.
      Generate only the main character and the two most mentioned supporting characters. Do not include anyone else.

      #{lines.join("\n")}
    PROMPT
  end
  private_class_method :build_character_seed_prompt

  def self.extract_generation_id(response)
    parsed = leonardo_parsed(response)
    return if parsed.blank?

    parsed.dig("sdGenerationJob", "generationId") ||
      parsed["generationId"] ||
      parsed.dig("generate", "generationId")
  end
  private_class_method :extract_generation_id

  def self.leonardo_parsed(response)
    return {} if response.blank?

    body = response.respond_to?(:parsed_response) ? response.parsed_response : response
    body = body.first if body.is_a?(Array)
    return {} unless body.is_a?(Hash)

    body.stringify_keys
  end
  private_class_method :leonardo_parsed

  def self.rate_limited_response?(response)
    parsed = leonardo_parsed(response)
    code = parsed.dig("extensions", "code").to_s
    message = [ parsed["error"], parsed["message"] ].compact.join(" ")
    code == "RATE_LIMIT_EXCEEDED" || message.match?(/too many pending|rate limit/i)
  end
  private_class_method :rate_limited_response?

  # "Insufficient tokens" (HTTP 402 in the body) is a billing problem, not a content one:
  # never soften prompts for it. The scene is left as it was so it can be retried once
  # credits are added (Story#enqueue_scene_generations! or the scene's generate button).
  def self.out_of_credits_response?(response)
    parsed = leonardo_parsed(response)
    status = parsed.dig("extensions", "statusCode").to_i
    message = [ parsed["error"], parsed["message"] ].compact.join(" ")
    status == 402 || message.match?(/insufficient (tokens|credits)|not enough (tokens|credits)/i)
  end
  private_class_method :out_of_credits_response?

  def self.log_out_of_credits(scene)
    Rails.logger.error("Leonardo is out of API credits: scene=#{scene.id} story=#{scene.story_id} was not generated. Add credits, then retry.")
    nil
  end
  private_class_method :log_out_of_credits

  def self.generation_status_payload(data)
    return {} if data.blank?

    hash = data.respond_to?(:parsed_response) ? data.parsed_response : data
    return {} unless hash.is_a?(Hash)

    hash = hash.stringify_keys
    pk   = hash["generations_by_pk"]
    pk.is_a?(Hash) ? pk.stringify_keys : hash
  end
  private_class_method :generation_status_payload

  def self.generation_status_value(payload)
    (payload["status"] || payload["job_status"]).to_s.upcase.presence
  end
  private_class_method :generation_status_value

  def self.generation_first_image(payload)
    images = payload["generated_images"] || payload["images"] || []
    image  = Array(images).first
    image.respond_to?(:stringify_keys) ? image.stringify_keys : image
  end
  private_class_method :generation_first_image

  def self.generation_image_url(image)
    return unless image.is_a?(Hash)

    image["url"].presence || image["src"].presence
  end
  private_class_method :generation_image_url

  def self.generation_video_url(payload)
    candidates = []
    first_image = generation_first_image(payload)
    if first_image.present?
      candidates.concat(
        [
          first_image["motionMP4URL"],
          first_image["motion_mp4_url"],
          first_image["url"],
          first_image["src"]
        ]
      )
    end

    videos = payload["generated_videos"] || payload["videos"] || []
    Array(videos).each do |video|
      video = video.respond_to?(:stringify_keys) ? video.stringify_keys : video
      next unless video.is_a?(Hash)

      candidates.concat([ video["url"], video["src"], video["motionMP4URL"], video["motion_mp4_url"] ])
    end

    urls = candidates.map(&:presence).compact
    urls.find { |url| url.to_s.match?(/\.mp4(\?|$)/i) } || urls.first
  end
  private_class_method :generation_video_url

  # Leonardo tags prompts (CHILD, NSFW, TRADEMARK...) and flags images nsfw while still
  # returning them; baby scenes are flagged all the time. A flag only counts when the
  # generation ended with nothing usable, otherwise we would pay to soften and redo a
  # perfectly good image (and keep the flagged one anyway once the rewrites run out).
  def self.generation_blocked?(status, payload, first_image)
    return true if status == "FAILED"
    return false unless status == "COMPLETE"
    return false if generation_image_url(first_image).present?

    first_image.blank? || image_nsfw?(first_image) || prompt_moderated?(payload)
  end
  private_class_method :generation_blocked?

  def self.image_nsfw?(image)
    return false if image.blank?

    ActiveModel::Type::Boolean.new.cast(image["nsfw"])
  end
  private_class_method :image_nsfw?

  def self.prompt_moderated?(payload)
    mods = payload["prompt_moderations"] || payload["promptModerations"]
    Array(mods).any? do |mod|
      next false unless mod.is_a?(Hash)

      classifications = mod["moderationClassification"] || mod["moderation_classification"]
      Array(classifications).any?(&:present?)
    end
  end
  private_class_method :prompt_moderated?

  def self.rewrite_blocked_scene_prompts(scene, instruction: nil, force: false)
    if !force && scene.image_prompt_rewrite_count.to_i >= MAX_PROMPT_REWRITES
      Rails.logger.info("Leonardo scene=#{scene.id}: prompt rewrite limit reached, not retrying")
      return false
    end

    original = StoryJsonNormalizer.normalize_ai_image_prompts(scene.ai_image_prompt)
    if original.blank?
      Rails.logger.error("Leonardo scene=#{scene.id}: no prompts to soften")
      return false
    end

    instruction = instruction.to_s.strip.presence || DEFAULT_PROMPT_REWRITE_INSTRUCTION
    softened = ChatGPTClient.soften_image_prompts(original, instruction: instruction)
    if softened.blank? || softened.size != original.size
      Rails.logger.error("Leonardo scene=#{scene.id}: soften_image_prompts returned unexpected prompts")
      return false
    end

    scene.ai_image_prompt = softened
    scene.images_data = []
    scene.leonardo_video_gen_id = nil
    scene.image_prompt_rewrite_count = scene.image_prompt_rewrite_count.to_i + 1
    scene.save
    Rails.logger.info("Leonardo scene=#{scene.id}: softened prompts instruction=#{instruction.inspect} and requeued generation")
    scene.enqueue_leonardo_generation!
    true
  rescue => e
    Rails.logger.error("Leonardo scene=#{scene.id}: failed to soften prompts #{e.message}")
    false
  end

  # Hailuo 2.3 text-to-video uses fixed presets per resolution (see dimension tables in docs).
  # Returns [width, height, mode] where mode is RESOLUTION_1080 or RESOLUTION_768.
  def self.hailuo_video_dimensions(image_width, image_height)
    w = image_width.to_i
    h = image_height.to_i
    return [ 1920, 1080, "RESOLUTION_1080" ] if w <= 0 || h <= 0

    ratio = w.to_f / h
    if ratio >= 1.34
      [ 1920, 1080, "RESOLUTION_1080" ]      # 16:9
    elsif ratio <= 0.75
      [ 1080, 1920, "RESOLUTION_1080" ]      # 9:16
    else
      [ 1080, 1080, "RESOLUTION_1080" ]      # 1:1
    end
  end

  def self.create_scene_motion_images(scene)
    # Get all the images in the scenes
    scene.images_data.each_with_index do |image_data, i|
      begin
        payload                   = {}
        payload["imageId"]        = image_data["leonardo_id"]
        payload["isPublic"]       = payload["isVariation"] = false
        payload["motionStrength"] = 4
        response                  = generate_asset(payload, MOTION_ENDPOINT)
        Rails.logger.info("Leonardo create_scene_motion_images scene=#{scene.id} response=#{response.inspect&.slice(0, 500)}")
        image_data.merge!({ "leonardo_motion_image_gen_id": response["motionSvdGenerationJob"]["generationId"] })
      rescue => e
        Rails.logger.error("Leonardo create_scene_motion_images scene=#{scene.id}: #{e.message}")
        scene.save
        Rails.logger.error("ERROR generation motion images from Leonardo scene=#{scene.id}")
      end
    end

    scene.save
    if scene.images_data.count == scene.ai_image_prompt.count
      # wee nee to schedule not at the same time
      CheckSceneMotionImagesGenerationStatusJob.set(wait: (2 + rand()).round(2).minutes).perform_later(scene)
    else
      Rails.logger.error("Error: scene.leonardo_gen_ids != scene.ai_image_prompt.count scene=#{scene.id}")
    end
  end
end
