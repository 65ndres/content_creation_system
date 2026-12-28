# Draws the base portrait of every cast member that has none yet, 10 seconds
# apart so Leonardo's pending-generation limit isn't hit.
#   bin/rails runner content_plans/anime-style/build_cast.rb [STYLE] [--all]
# --all redraws every portrait, not only the missing ones.
style = ARGV.find { |a| !a.start_with?("--") } || "anime"
members = CastMember.styled(style).to_a
members = members.reject(&:portrait?) unless ARGV.include?("--all")
members.each_with_index do |member, i|
  member.update!(portrait_gen_id: nil)
  GenerateCastPortraitJob.set(wait: (i * 10).seconds).perform_later(member)
end
puts "queued #{members.size} portraits: #{members.map(&:name).join(', ')}"
