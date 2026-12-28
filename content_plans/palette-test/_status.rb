s = Story.find(ARGV.first)
sc = s.scenes.order(:id)
drawn = sc.count { |c| c.images_data.first.is_a?(Hash) && c.images_data.first["static_url"].present? }
puts "#{s.id} drawn=#{drawn}/#{sc.size} reviews=#{sc.count { |c| c.image_reviews.present? }} videos=#{sc.count { |c| c.merged_audio_video_url.present? }} final=#{s.video_completed? rescue '?'}"
