# Queues every story in a weekly content plan (see 2026-12-21_promesas_week.yml).
#   bin/rails runner content_plans/create_week.rb content_plans/<plan>.yml [--dry-run]
# Skips a story whose exact source text already exists in the project, so it is
# safe to run twice. Finished videos land in the project's Approvals tab.
require "yaml"

path = ARGV.find { |a| !a.start_with?("--") } or abort("usage: create_week.rb PLAN.yml [--dry-run]")
dry_run = ARGV.include?("--dry-run")
plan = YAML.safe_load_file(path, permitted_classes: [ Date ])
project = Project.find_by!(name: plan.fetch("project"))
defaults = project.new_story.attributes.slice("image_generation_model", "video_generation_model")

plan.fetch("stories").each do |entry|
  type = project.story_types.find_by!(name: entry.fetch("story_type"))
  text = entry.fetch("text").strip
  tag = "#{entry["date"]} #{entry["time"]} #{entry["label"]}"

  if project.sources.exists?(text: text)
    puts "skip (already queued): #{tag}"
    next
  end
  if dry_run
    puts "would queue: #{tag} [#{type.name}]"
    next
  end

  source = project.sources.create!(text: text)
  story = Story.create!(defaults.merge(story_type: type, source: source, auto_produce: true))
  puts "queued story #{story.id}: #{tag}"
end
