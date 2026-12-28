# Moves an anime story to its ink type ("The Twelve (anime)" -> "The Twelve
# (ink)") and redraws every scene in the ink comic style: ChatGPT rewrites all
# the scene prompts at once with the ink type's rules (same moment, people,
# place, and camera; palette colors; the ink cast called by name), then each
# scene goes through the normal pipeline (Nano Banana 2 with portraits and
# style examples, image review, scene video, final video). The narration and
# audio stay. The anime version is saved first and RESTORE=1 puts it back.
#   bin/rails runner content_plans/palette-test/redraw_story_ink.rb STORY_ID
#   DRY=1 ... prints the new prompts only.  ONLY=2010,2011 redraws some scenes.
#   RESTORE=1 ... back to the anime type, prompts, and pictures.
story = Story.find(ARGV.first)
backup = Rails.root.join("content_plans/palette-test/backup-story-#{story.id}-anime.json")

def requeue(scene, prompt, wait)
  scene.apply_prompt_text!(prompt) if prompt
  scene.reset_visual_generation!
  scene.image_reviews = []
  scene.save!
  scene.send(:clear_story_video!)
  scene.enqueue_leonardo_generation!(wait: wait)
end

if ENV["RESTORE"]
  data = JSON.parse(File.read(backup))
  story.update!(story_type_id: data["story_type_id"], characters: data["characters"])
  data["scenes"].each do |id, saved|
    scene = story.scenes.find(id)
    scene.update!(ai_image_prompt: saved["prompts"], images_data: saved["images_data"], image_reviews: [])
    scene.rebuild_slideshow_video!
  end
  puts "restored the anime version of story #{story.id}; the video is rebuilding"
  exit
end

ink_type = story.project.story_types.find_by!(name: story.story_type.name.sub(/\(anime[^)]*\)/, "(ink)"))
unless File.exist?(backup)
  File.write(backup, JSON.pretty_generate(
    "story_type_id" => story.story_type_id, "characters" => story.characters,
    "scenes" => story.scenes.order(:id).to_h { |s| [ s.id, { "prompts" => s.ai_image_prompt, "images_data" => s.images_data } ] }
  ))
end
anime = JSON.parse(File.read(backup))
scenes = story.scenes.order(:id).to_a
old_prompts = scenes.map { |s| Array(anime.dig("scenes", s.id.to_s, "prompts")).join("\n\n") }

# The ink cast this story uses: the shared characters its prompts or text name.
cast = ink_type.cast_members.select(&:portrait?)
text = [ story.text, *old_prompts, *Array(anime["characters"]).map { |c| c["name"] } ].join("\n")
named = cast.select { |m| m.mentioned_in?(text) }
named |= cast.select { |m| m.name.include?("Wise Man") } if text.match?(/wise men|magi/i)
named |= cast.select { |m| m.name == "Baby Jesus" } if text.match?(/newborn|baby|infant|swaddl/i)
named |= cast.select { |m| m.name == "Child Jesus" } if text.match?(/young child|small child|child Jesus/i)

paragraphs = ink_type.scenes_json_prompts.split(/\n\s*\n/)
rules = paragraphs.select { |p| p.start_with?("COLOR AND LIGHT", "Start every image prompt", "PEOPLE MUST LOOK THE SAME", "Each image prompt must") }
instruction = <<~TEXT
  You convert the image prompts of a short video from an anime style to a hand-inked graphic novel style. Below are
  the new style's rules, the characters with a fixed design, and the old prompts, numbered. Rewrite every prompt so it
  shows exactly the same moment: the same people, actions, poses, place, and camera shot. Change only the style:
  start with the new opener, end with the new style block word for word, use only the new palette colors, and remove
  every anime, glow, bloom, lens flare, sparkle, and haze word. Call each character with a fixed design by exactly the
  name below and do not describe their face, hair, beard, age, or clothes; the old prompts may call them something
  else (for example 'Elder Magus' or 'Elderly Wise Man' is 'Elder Wise Man'; 'Family Father' is 'Family father';
  'Unnamed Galilean Disciple One' is 'Young Galilean disciple'; Jesus as a newborn is 'Baby Jesus' and as a small
  child is 'Child Jesus'; 'the wise men from the east' are 'Elder Wise Man, Middle Wise Man, and Young Wise Man').
  Light rays appear only where the old prompt shows a divine moment itself (an angel, a vision, the star, a
  miracle); never put rays, a glow, or a halo around Baby Jesus, Child Jesus, or anyone else otherwise.
  Any other person gets a short fixed look in palette colors, the same in every prompt. Keep each prompt under 2500
  characters. Return only JSON: {"prompts": ["...", "..."]} with exactly #{old_prompts.size} prompts in the same order.

  NEW STYLE RULES:
  #{rules.join("\n\n")}

  CHARACTERS WITH A FIXED DESIGN: #{named.map(&:name).join(', ')}.

  OLD PROMPTS:
  #{old_prompts.each_with_index.map { |p, i| "#{i + 1}. #{p}" }.join("\n\n")}
TEXT

raw = ChatGPTClient.send(:responses_request, [ { "role" => "user", "content" => [ { "type" => "input_text", "text" => instruction } ] } ])
prompts = Array(JSON.parse(raw.gsub(/```(?:json)?/, "").strip)["prompts"])
abort "got #{prompts.size} prompts for #{scenes.size} scenes" unless prompts.size == scenes.size
style_block = paragraphs.find { |p| p.start_with?("Start every image prompt") }[/'(Style: .*)'\z/m, 1]
prompts = prompts.map { |p| p.include?("Style: hand-inked") ? p : "#{p.strip} #{style_block}" }

if ENV["DRY"]
  scenes.zip(prompts).each { |s, p| puts "#{s.id}: #{p}\n\n" }
  puts "cast: #{named.map(&:name).join(', ')}"
  exit
end

# The story's character list for the image review: the ink cast it uses, then
# its other characters (groups, crowds) in palette colors.
words = { /glossy\s+([\w\s-]*?)anime eyes/i => '\1eyes', /anime /i => "", /turquoise|sky-blue/i => "steel blue",
          /indigo/i => "deep teal", /ochre/i => "antique gold", /olive(?![- ]skin| skin| tone|-brown)/i => "slate teal",
          /rust(?:-red| red)?/i => "copper", /\bsand(?:-colored| beige)?\b/i => "pale gold" }
others = Array(anime["characters"]).reject { |c| named.any? { |m| m.names.any? { |n| n.casecmp?(c["name"].to_s) } } || c["name"].to_s.match?(/\A(Jesus|Matthew|Mary Magdalene|Mary of Bethany|John the Baptist)\z/) }
others = others.reject { |c| c["name"].to_s.match?(/Magus|Wise Man|Family|Bishop|Galilean Disciple/i) }
others = others.map { |c| c.merge("physical_description" => words.reduce(c["physical_description"].to_s) { |t, (from, to)| t.gsub(from, to) }) }
story.update!(story_type: ink_type, characters: named.map(&:to_character) + others)

only = ENV["ONLY"].to_s.split(",").map(&:to_i)
queued = 0
scenes.zip(prompts).each do |scene, prompt|
  next if only.any? && !only.include?(scene.id)

  requeue(scene, prompt, (queued * 30).seconds)
  queued += 1
  puts "QUEUED #{scene.id}"
end
puts "story #{story.id} is now #{ink_type.name}; #{queued} scenes redrawing"
