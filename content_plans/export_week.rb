# Lists the finished videos of a weekly content plan with their captions, as JSON
# for export_week.sh, which copies them into a folder per day on the Desktop.
#   bin/rails runner content_plans/export_week.rb content_plans/<plan>.yml
# Each plan story is matched to the newest story made from its exact source text,
# and each Serenity verse to the newest verse + teaching story (karaoke or cards) that opens with its
# reference. A pending caption missing its book-and-chapter hashtag gets it here,
# so the Approvals tab and the exported text match.
require "yaml"
require "json"

path = ARGV.first or abort("usage: export_week.rb PLAN.yml")
plan = YAML.safe_load_file(path, permitted_classes: [ Date ])
project = Project.find_by!(name: plan.fetch("project"))
stories = Story.joins(:story_type).where(story_types: { project_id: project.id }).includes(:source).order(id: :desc)
# Karaoke or 10-second cards: any verse + teaching type (the newest story wins).
verse_type_ids = project.story_types.select(&:verse_teaching?).map(&:id)
host_root = ENV.fetch("VIDEO_EDITOR_HOST_DIR", "/home/andres/Desktop/codes/video_editor")

entries = plan.fetch("stories").map do |entry|
  text = entry.fetch("text").strip
  [ entry, stories.find { |s| s.source&.text.to_s.strip == text } ]
end
entries += Array(plan["serenity_verses"]).map do |verse|
  reference = verse.fetch("reference")
  story = stories.find { |s| verse_type_ids.include?(s.story_type_id) && s.source&.text.to_s.start_with?(reference) }
  [ { "date" => verse["date"], "time" => "17:00", "label" => "Verse: #{reference}" }, story ]
end

rows = entries.map do |entry, story|
  row = { date: entry["date"].to_s, time: entry["time"].to_s, label: entry["label"].to_s, story_id: story&.id }
  next row.merge(status: "missing") unless story
  next row.merge(status: story.queue_state) unless story.queue_done? && story.video_url.present? && File.exist?(story.video_url)

  post = Post.find_by(story_id: story.id)
  caption = post&.caption.to_s
  tag = ChatGPTClient.bible_chapter_hashtag(story.source&.text)
  if tag && caption.present? && !ChatGPTClient.hashtag_in?(caption, tag)
    caption = "#{caption} #{tag}"
    post.update!(caption: caption) if post.pending?
  end
  row.merge(status: "ready", video: story.video_url.sub("/apps/video_editor", host_root), caption: caption)
end

puts "EXPORT_JSON=#{JSON.generate(rows)}"
