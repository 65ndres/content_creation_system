class CreateSceneAudioJob < ApplicationJob
  queue_as :default

  # A story asks for every scene's narration at once, more than the ElevenLabs
  # plan runs in parallel; the refused ones try again a little later, spread out.
  retry_on ElevenlabsClient::RateLimited, attempts: 12, wait: ->(executions) { 15 * executions + rand(30) }

  def perform(*args)
    scene = args.first
    Rails.logger.info("CreateSceneAudioJob scene=#{scene.id}")
    audio_bytes = if scene.story.story_type.verse_cards?
      VerseCardAudio.create(scene) # a slice of the music instead of a narrator
    else
      ElevenlabsClient.create_audio_file(scene)
    end
    scene.reload
    if audio_bytes.to_s.bytesize.positive? || scene.audio.attached?
      VideoEditorClient.persist_scene_media(scene, persist_audio: true, audio_bytes: audio_bytes)
    end
    if (scene.video_url.present? || scene.captions_only?) && scene.audio.attached?
      MergeAudioVideoJob.set(wait: 1.minutes).perform_later(scene)
    end
  end
end
