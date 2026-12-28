# Loads db/seeds/cast_members.yml (the same code as db/seeds.rb, without
# re-seeding projects and story types).
#   bin/rails runner content_plans/anime-style/load_cast.rb
YAML.load_file(Rails.root.join("db/seeds/cast_members.yml")).each do |attrs|
  attrs = attrs.dup
  project = Project.find_by!(name: attrs.delete("project"))
  member = project.cast_members.find_or_initialize_by(style: attrs["style"], name: attrs["name"])
  member.assign_attributes(attrs)
  puts "#{member.new_record? ? 'added' : (member.changed? ? 'updated' : 'unchanged')}: #{member.name}"
  member.save!
end
