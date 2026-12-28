require "json"
require "open3"

class ChatGPTClient
  RESPONSES_URL = "https://api.openai.com/v1/responses".freeze
  CHAT_MODEL      = ENV.fetch("OPENAI_CHAT_MODEL", "gpt-5.5").freeze

  def self.generate_source_text(prompt)
    responses_request(prompt.to_s)
  end

  STORY_TYPE_GENERATION_PROMPT = <<~PROMPT.squish
    Create a reusable story type for a short-form video pipeline.
    Return ONLY valid JSON with no markdown fences or commentary. Use this structure:
    {
      "name": "short display name",
      "story_prompt_text": "instructions that take a source article and write voice-over narration",
      "scenes_json_prompts": "instructions that take that narration and return JSON image prompts",
      "visual_style": "the exact art style every image must use: medium, rendering, line work, lighting, color palette, texture"
    }
    visual_style must match the style that scenes_json_prompts asks for, word for word where it gives a style phrase.
    scenes_json_prompts must tell the model to return JSON with a key "pairs", an array of objects.
    Each object must have "original" (a narration sentence) and "aiImagePrompts" (an array of exactly one prompt string).
    Those prompt strings must stay under 1500 characters and describe action, setting, and mood only — no character physical descriptions.
    User request:
  PROMPT

  def self.generate_story_type_draft(prompt)
    raw = ""
    raw = responses_request("#{STORY_TYPE_GENERATION_PROMPT}\n#{prompt}")
    data = JSON.parse(raw.to_s.gsub("```json", "").gsub("```", "").strip)
    data = {} unless data.is_a?(Hash)
    {
      "name" => data["name"].to_s,
      "story_prompt_text" => data["story_prompt_text"].to_s,
      "scenes_json_prompts" => data["scenes_json_prompts"].to_s,
      "visual_style" => data["visual_style"].to_s
    }
  rescue JSON::ParserError
    {
      "name" => "",
      "story_prompt_text" => raw.to_s,
      "scenes_json_prompts" => "",
      "visual_style" => ""
    }
  end

  VISUAL_STYLE_EXTRACTION_PROMPT = <<~PROMPT.squish
    The instructions below tell a model how to write AI image prompts for a story.
    Extract only the visual art style those images must share: the required opening style phrase, art medium,
    rendering, line work, lighting, color palette names, texture, and any style block, copied word for word.
    Leave out JSON format rules, scene splitting, narration, length limits, and per-scene content.
    Return ONLY the style text, under 500 characters, with no commentary or quotes.
    Instructions:
  PROMPT

  def self.extract_visual_style(scenes_json_prompts)
    return "" if scenes_json_prompts.blank?

    style = responses_request("#{VISUAL_STYLE_EXTRACTION_PROMPT}\n#{scenes_json_prompts}").to_s.strip
    style.gsub(/\A["'`]+|["'`]+\z/, "").strip
  rescue StandardError => e
    Rails.logger.error("ChatGPTClient extract_visual_style failed: #{e.message}")
    ""
  end

  def self.generate_story_text(story)
    input = story.source.text.to_s + story.story_type.story_prompt_text.to_s
    responses_request(input)
  end

  CHARACTERS_EXTRACTION_PROMPT = <<~PROMPT.squish
    Based on the story below, list every character (named or clearly recurring unnamed roles).
    For each character, provide a very detailed, fixed physical description suitable for consistent
    AI image and video generation. alwys include age or age range, build, face, hair type, hair color, skin tone where
    relevant, typical clothing, and distinguishing features.
    Do not add special characters, keep it simple and clean.

    Return ONLY valid JSON with no markdown fences or commentary. Use this structure:
    { "characters": [ { "name": "Character Name", "physical_description": "Very detailed description..." } ] }
  PROMPT

  CHARACTER_RULES_NOTE = <<~NOTE.squish
    The image instructions below decide how people may be drawn. Where they disagree with the guidance above
    (for example they limit which details to describe, fix outfit colors, reserve a garment for one character,
    say someone is drawn as another character, or say someone is never drawn as a person), follow the image
    instructions. Leave out any character they say must not be drawn as a person.
  NOTE

  def self.generate_story_characters(story, fixed_cast: [])
    story_type = story.story_type
    parts = [ CHARACTERS_EXTRACTION_PROMPT.strip ]

    style = story_type.seed_visual_style
    if style.present?
      parts << "The characters will be drawn in this visual style: #{style}. " \
               "Describe clothing and colors that fit this style; do not name a different art style."
    end

    if story_type.scenes_json_prompts.present?
      parts << "#{CHARACTER_RULES_NOTE}\nImage instructions:\n#{story_type.scenes_json_prompts.strip}\nEnd of image instructions."
    end

    names = StoryJsonNormalizer.normalize_characters(fixed_cast).map { |c| c["name"] }
    if names.any?
      parts << "These characters are already designed, so do not list them, and leave out anyone the image " \
               "instructions say is drawn as one of them: #{names.join(', ')}."
    end

    parts << "Story: #{story.text}"
    responses_request(parts.join("\n\n"))
  end

  SOFTEN_IMAGE_PROMPTS = <<~PROMPT.squish
    Rewrite each AI image and video generation prompt using the instruction below.
    Keep the same characters, setting, narrative, and visual style.
    Image safety filters react to sensitive words even when negated, so remove sensitive concepts instead of negating them:
    never write words such as blood, wound, injury, violence, harm, trampling, crushing, fallen, or nude, not even as "no blood" or "unharmed".
    Describe only what is visible, in calm positive terms. Show crowds as a few people standing apart with space between them,
    never pressed together or tangled; keep everyone fully clothed and upright.
    Do not add commentary or markdown.
    Return ONLY valid JSON with this structure:
    { "prompts": ["rewritten prompt 1", "rewritten prompt 2"] }
    Use the same number of prompts, in the same order.
  PROMPT

  DEFAULT_PROMPT_REWRITE_INSTRUCTION = "make this scene less violent, and remove blood"

  def self.soften_image_prompts(prompts, instruction: nil)
    prompts = StoryJsonNormalizer.normalize_ai_image_prompts(prompts)
    return [] if prompts.blank?

    instruction = instruction.to_s.strip.presence || DEFAULT_PROMPT_REWRITE_INSTRUCTION
    numbered = prompts.each_with_index.map { |prompt, i| "#{i + 1}. #{prompt}" }.join("\n\n")
    response = responses_request(
      "#{SOFTEN_IMAGE_PROMPTS}\n\nInstruction: #{instruction}\n\nPrompts:\n#{numbered}"
    )
    data     = JSON.parse(response.gsub("```json", "").gsub("```", "").strip)
    rewritten = StoryJsonNormalizer.normalize_ai_image_prompts(data["prompts"] || data)
    Rails.logger.info("ChatGPTClient soften_image_prompts count=#{rewritten.size} instruction=#{instruction}")
    rewritten
  rescue JSON::ParserError, StandardError => e
    Rails.logger.error("ChatGPTClient soften_image_prompts failed: #{e.message}")
    []
  end

  SUMMARIZE_NARRATION_PROMPT = <<~PROMPT.squish
    Rewrite this short voice-over narration in fewer words so it can be spoken in under 5 seconds.
    Keep the same meaning, characters, and facts. Do not add new details, titles, or commentary.
    Return ONLY the rewritten narration text.
  PROMPT

  def self.summarize_narration(text)
    original = text.to_s.strip
    return "" if original.blank?

    rewritten = responses_request("#{SUMMARIZE_NARRATION_PROMPT}\n\nNarration:\n#{original}").to_s.strip
    rewritten = rewritten.gsub(/\A["'`]+|["'`]+\z/, "").strip
    return "" if rewritten.blank? || rewritten.casecmp?(original)
    return "" if rewritten.split(/\s+/).size >= original.split(/\s+/).size

    rewritten
  rescue StandardError => e
    Rails.logger.error("ChatGPTClient summarize_narration failed: #{e.message}")
    ""
  end

  POST_CAPTION_PROMPT = <<~PROMPT.freeze
    Write one social media caption for this short vertical video. The same caption is posted to
    Instagram Reels and Facebook, so keep it natural on both.

    Rules:
    - Open with a hook from the story in one short line. Never start with "In this video".
    - Then one to three short sentences on what happens in the story.
    - Then the teaching on its own line, starting with "✨ The teaching:" (in Spanish,
      "✨ La enseñanza:"): the lesson of the story for the viewer's life, in one or two sentences.
      Every caption has it. If a teaching is given below, use it word for word.
    - Then a short call to action, and the hashtags on the last line.
    - Plain text with blank lines between the parts, no markdown, no quotation marks around it.
    - Follow the project's caption style below for tone, call to action and hashtags. If it gives
      no hashtags, add 3 to 5 relevant ones on the last line.
    - Write in the same language as the narration.

    Return ONLY the caption.
  PROMPT

  def self.generate_post_caption(story)
    narration = story.text.to_s.gsub(/\[[^\]]*\]/, " ").squish
    style = story.project&.caption_style.presence || "Warm, short, inviting."
    input = "#{POST_CAPTION_PROMPT}\nProject: #{story.project&.name}\nCaption style: #{style}\n\nNarration:\n#{narration}"
    teaching = post_caption_teaching(story)
    input += "\n\nTeaching (use word for word):\n#{teaching}" if teaching.present?
    tag = bible_chapter_hashtag(story.source&.text)
    input += "\n\nInclude this hashtag with the others on the last line: #{tag}" if tag
    caption = responses_request(input).to_s.strip.gsub(/\A["'`]+|["'`]+\z/, "").strip
    return caption if tag.nil? || caption.blank? || hashtag_in?(caption, tag)

    "#{caption} #{tag}"
  end

  # A story read from one Bible passage opens with its reference: "Luke chapter 1,
  # verses 39 to 45." for a Gospel, "Isaiah 9:6" for a verse of the day. Its
  # caption carries the book and chapter as one hashtag (#Luke1, #Isaiah9,
  # #1Corinthians13), which people search for. Nil for stories with no reference.
  BIBLE_REFERENCE = /\A\s*((?:[1-3]\s?)?\p{Lu}\p{L}+(?:\s+(?:of\s+|de\s+)?\p{Lu}\p{L}+)*)\s+(?:(?:chapter|cap[ií]tulo)\s+(\d+)|(\d+):\d+)/
  # True when caption has exactly this hashtag: #John1 is not in "#John114".
  def self.hashtag_in?(caption, tag)
    caption.to_s.match?(/#{Regexp.escape(tag)}(?![\p{L}\p{N}_])/i)
  end

  def self.bible_chapter_hashtag(source_text)
    match = BIBLE_REFERENCE.match(source_text.to_s.lines.first.to_s)
    return unless match

    book = match[1].split(/\s+/).map { |word| word[0].upcase + word[1..] }.join
    "##{book}#{match[2] || match[3]}"
  end

  # The teaching a verse + teaching story already has from Serenity, so the
  # caption carries it as written instead of a paraphrase.
  def self.post_caption_teaching(story)
    return unless story.story_type&.verse_teaching?

    script = VerseTeachingScript.new(story.source&.text)
    script.teaching if script.valid?
  end
  private_class_method :post_caption_teaching

  SCENE_IMAGE_REVIEW_PROMPT = <<~PROMPT.squish
    You check one AI-generated illustration for a short narrated video before it is published.
    Compare it with the art style, the story's characters, the story, this scene's narration and the image prompt below.
    Fail it ONLY for a serious problem that would embarrass the channel or confuse a viewer:
    a baby or small child with a beard, mustache, stubble or a grown man's face;
    an adult figure where the scene needs a baby (for example in the manger);
    a main character whose age is plainly wrong (an old character drawn young or middle-aged, a child drawn as an adult);
    the wrong main characters, or the main subject of the narration missing;
    a character who has a reference portrait below drawn as a clearly different person (a different face, age,
    hair or beard color, or clothes);
    broken anatomy (extra or missing limbs, fingers or heads, merged bodies, melted or distorted faces);
    readable or garbled text, letters, numbers or watermarks;
    the picture split into two or more panels, frames, or stacked pictures instead of one single scene;
    the scene drawn sideways or upside down (people lying at 90 degrees in an upright frame);
    clearly modern objects or clothing in an ancient or historical scene;
    a completely different art style, or anything indecent or disrespectful.
    Do NOT fail it for: colors outside the palette, small differences in clothing, accessories, head coverings,
    hair or beard length or exact color, background or extra people (their number, age or hair),
    lit or unlit candles and similar props, composition, framing, or image orientation.
    Write those minor differences under notes instead; notes never fail an image.
    Return ONLY valid JSON with no markdown fences:
    {"ok": true or false, "problems": ["one short sentence per serious problem"], "notes": ["minor differences"], "fixed_prompt": "..."}.
    ok is false exactly when problems is not empty.
    When ok is false, fixed_prompt is the image prompt rewritten so the serious problems cannot happen again:
    keep its art style text, scene and colors, and state each fix plainly in the prompt
    (for example "Zacharias is an old man of about seventy with Soft White hair and a Soft White beard",
    or "the newborn baby in the manger has a small round beardless baby face"). Keep it under 1500 characters.
    When ok is true, fixed_prompt is "".
  PROMPT

  # The vision model's verdict on one scene image:
  # { "ok" => true/false, "problems" => [...], "fixed_prompt" => "..." }.
  # Raises when the request fails or the answer is not JSON.
  REVIEW_PORTRAITS = 3

  def self.review_scene_image(scene, image_url:, prompt:)
    story = scene.story
    characters = StoryJsonNormalizer.normalize_characters(story.characters).map do |character|
      "- #{character['name']}: #{character['physical_description']}"
    end
    context = [
      SCENE_IMAGE_REVIEW_PROMPT,
      "Art style:\n#{story.story_type.visual_style.presence || 'not given'}",
      "Characters:\n#{characters.presence&.join("\n") || 'none described'}",
      "Story:\n#{story.text.to_s.truncate(6000)}",
      "This scene's narration:\n#{scene.text}",
      "Image prompt:\n#{prompt}"
    ].join("\n\n")
    content = [ { "type" => "input_text", "text" => context },
                { "type" => "input_image", "image_url" => image_url } ]
    # Reference portraits of the shared cast members the prompt names, after the image under review.
    LeonardoClient.scene_cast_members(prompt, story).first(REVIEW_PORTRAITS).each do |member|
      content << { "type" => "input_text", "text" => "Reference portrait of #{member.name} (not the image under review):" }
      content << { "type" => "input_image", "image_url" => member.portrait_url }
    end
    input = [ { "role" => "user", "content" => content } ]

    raw = responses_request(input).to_s
    data = JSON.parse(raw.gsub(/```(?:json)?/, "").strip)
    raise "image review answer is not a JSON object" unless data.is_a?(Hash) && [ true, false ].include?(data["ok"])

    problems = Array(data["problems"]).map(&:to_s).reject(&:blank?)
    { "ok" => data["ok"] && problems.empty?, "problems" => problems,
      "notes" => Array(data["notes"]).map(&:to_s).reject(&:blank?), "fixed_prompt" => data["fixed_prompt"].to_s.strip }
  end

  def self.generate_scene_images_prompts(story)
    story_type = story.story_type
    input = story_type.scenes_json_prompts.to_s + " " + story.text.to_s
    if story.characters.present? && !story.leonardo_direct_video?
      input += character_reference_block(story)
    end
    input += scene_text_length_block(story_type)
    input += leonardo_video_prompt_block if story.leonardo_direct_video?
    text  = responses_request(input)
    Rails.logger.info("ChatGPTClient scene prompts response story=#{story.id} body=#{text&.slice(0, 500)}")
    text
  end

  # Shared cast members (CastMember) are drawn from their portraits, which are
  # added to each image request, so the prompts only need their exact names.
  def self.character_reference_block(story)
    shared = story.story_type.cast_members.map { |member| member.name.downcase }
    characters = StoryJsonNormalizer.normalize_characters(story.characters)
    designed, others = characters.partition { |character| shared.include?(character["name"].to_s.downcase) }

    block = ""
    if others.any?
      block += "\n\nCharacter reference (use these exact physical descriptions whenever a character appears in a prompt):\n" +
               others.map { |character| "- #{character['name']}: #{character['physical_description']}" }.join("\n")
    end
    if designed.any?
      block += "\n\nCharacters with a fixed design (their reference portrait is added to every image automatically): " \
               "#{designed.map { |character| character['name'] }.join(', ')}. Whenever one of them is on screen, call them by " \
               "exactly that name, and do not describe their face, age, hair, beard or clothes."
    end
    block
  end
  private_class_method :character_reference_block

  def self.leonardo_video_prompt_block
    "\n\nLeonardo video prompt rules: Each `aiImagePrompts` string must be at most " \
      "#{LeonardoClient::MAX_HAILUO_PROMPT_LENGTH} characters. Refer to each visible character by name; " \
      "their physical descriptions are added automatically, so do not include clothing, age, face, hair, or body details. " \
      "Describe only the action, setting, mood, and visual style."
  end
  private_class_method :leonardo_video_prompt_block

  def self.scene_text_length_block(story_type)
    min_chars = story_type.scene_text_min_chars
    max_chars = story_type.scene_text_max_chars

    "\n\nScene text length rules: Each `original` string should be between #{min_chars} and #{max_chars} " \
      "characters (inclusive). Combine whole sentences, or split them, so every `original` fits this range. " \
      "Only break between pieces at a period, question mark, exclamation mark, ellipsis, semicolon or colon, " \
      "or if there is no other choice at a comma. Never break in the middle of a phrase (for example never " \
      "\"You tiptoe out\" | \"of the nursery\"): every `original` must end with one of those punctuation marks. " \
      "Keeping phrases whole matters more than the range, so go past the maximum rather than cut a phrase."
  end
  private_class_method :scene_text_length_block

  def self.responses_request(input)
    api_key = ENV["OPENAI_API_KEY"].presence || ENV["CHATGPT_KEY"]
    raise KeyError, "Set OPENAI_API_KEY or CHATGPT_KEY" if api_key.blank?

    body = { "model" => CHAT_MODEL, "input" => input }
    cmd  = [
      # No -f: OpenAI's error body says why a request failed (out of credits, rate limited…).
      "curl", "-sS",
      RESPONSES_URL,
      "-H", "Content-Type: application/json",
      "-H", "Authorization: Bearer #{api_key}",
      # The body goes through stdin: an image review can be too big for an argument.
      "--data-binary", "@-"
    ]

    stdout, stderr, status = Open3.capture3(*cmd, stdin_data: body.to_json)
    unless status.success?
      Rails.logger.error("ChatGPTClient curl failed: #{stderr}")
      raise "OpenAI request failed: #{stderr.presence || stdout}"
    end

    parsed = JSON.parse(stdout)
    if parsed["error"].present?
      Rails.logger.error("ChatGPTClient API error: #{parsed['error']}")
      error = parsed["error"].is_a?(Hash) ? parsed["error"] : { "message" => parsed["error"].to_s }
      raise "OpenAI: #{error['message']} (#{error['code'].presence || error['type']})"
    end

    text = extract_responses_output_text(parsed)
    raise "Empty model output" if text.blank?

    text
  rescue JSON::ParserError => e
    Rails.logger.error("ChatGPTClient invalid JSON: #{e.message} body=#{stdout&.slice(0, 500)}")
    raise
  end

  def self.extract_responses_output_text(parsed)
    return unless parsed.is_a?(Hash)

    if parsed["output_text"].is_a?(String) && parsed["output_text"].present?
      return parsed["output_text"]
    end

    output = parsed["output"]
    return unless output.is_a?(Array)

    texts = []
    output.each do |item|
      next unless item.is_a?(Hash) && item["type"] == "message"

      Array(item["content"]).each do |part|
        next unless part.is_a?(Hash)

        if part["type"] == "output_text" && part["text"].present?
          texts << part["text"]
        elsif part["text"].present?
          texts << part["text"]
        end
      end
    end

    texts.join
  end
  private_class_method :extract_responses_output_text
end
