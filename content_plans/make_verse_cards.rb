# Queues a 10-second verse card video (Verse + Teaching (cards)) for every day
# of a date range, from Serenity's verse of the day, the same as the Verse video
# tab with Style "10-second cards". Card videos are short, so they go ahead of
# any longer story still waiting in the queue.
#   bin/rails runner content_plans/make_verse_cards.rb 2026-12-28 2027-01-03 [en|es]
from, to, locale = ARGV
locale ||= "en"
type = StoryType.find_by!(name: "Verse + Teaching (cards)")
abort "No music at #{type.card_music_path}" unless File.exist?(type.card_music_path)
first_waiting = Story.queue_waiting.first&.queued_at

(Date.iso8601(from)..Date.iso8601(to)).each_with_index do |date, i|
  verse = SerenityClient.verse_of_the_day(locale: locale, date: date)
  script = VerseTeachingScript.new(verse.to_source_text, cards: true)
  next puts("skip #{date}: #{verse.reference} has no teaching") unless script.valid?

  if type.project.sources.exists?(text: verse.to_source_text) &&
     Story.where(story_type: type, source: type.project.sources.where(text: verse.to_source_text)).exists?
    next puts("skip #{date}: #{verse.reference} already has a card video")
  end

  source = type.project.sources.create!(text: verse.to_source_text)
  queued_at = first_waiting ? first_waiting - 1.minute + i.seconds : nil
  story = Story.create!(story_type: type, source: source, auto_produce: true,
                        image_generation_model: LeonardoClient::DEFAULT_IMAGE_MODEL, queued_at: queued_at)
  puts "queued story #{story.id}: #{date} #{verse.reference}"
rescue SerenityClient::Error => e
  puts "skip #{date}: #{e.message}"
end
