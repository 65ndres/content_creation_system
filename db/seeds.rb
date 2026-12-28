# Records the application needs in every environment. Idempotent: safe to run with bin/rails db:seed at any time.
#
# Projects and story types are copied from the local database (db/seeds/projects.yml and
# db/seeds/story_types.yml). Each one is created or updated by name, so this is safe to re-run.
# Outro videos are linked by name within the project when they exist; outro files live in
# Active Storage and are not seeded, so upload them first (/outro_videos) and seed again.

projects = YAML.load_file(Rails.root.join("db/seeds/projects.yml")).map do |attrs|
  attrs = attrs.dup
  default_type = attrs.delete("default_story_type")
  default_outro = attrs.delete("default_outro_video")
  project = Project.find_or_initialize_by(name: attrs["name"])
  project.assign_attributes(attrs)
  project.save!
  puts "Seeded project: #{project.name}"
  [ project, default_type, default_outro ]
end

YAML.load_file(Rails.root.join("db/seeds/story_types.yml")).each do |attrs|
  attrs = attrs.dup
  project = Project.find_by!(name: attrs.delete("project"))
  outro_name = attrs.delete("outro_video")
  type = StoryType.find_or_initialize_by(name: attrs["name"])
  type.assign_attributes(attrs.merge("project" => project))
  type.outro_video = project.outro_videos.find_by(name: outro_name) if outro_name
  type.save!
  puts "Seeded story type: #{type.name}#{" (outro '#{outro_name}' not found)" if outro_name && type.outro_video.nil?}"
end

# Shared recurring characters (CastMember). Portraits are drawn afterwards, from the Cast page.
YAML.load_file(Rails.root.join("db/seeds/cast_members.yml")).each do |attrs|
  attrs = attrs.dup
  project = Project.find_by!(name: attrs.delete("project"))
  member = project.cast_members.find_or_initialize_by(style: attrs["style"], name: attrs["name"])
  member.assign_attributes(attrs)
  member.save!
end
puts "Seeded #{CastMember.count} cast members"

# Project defaults point at story types and outros, so they are set once those exist.
projects.each do |project, default_type, default_outro|
  project.default_story_type = project.story_types.find_by(name: default_type) if default_type
  project.default_outro_video = project.outro_videos.find_by(name: default_outro) if default_outro
  project.save! if project.changed?
end
