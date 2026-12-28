require "test_helper"
require "open3"
require "minitest/mock"

class VerseCardAudioTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup do
    @dir = Dir.mktmpdir
    @music = File.join(@dir, "music.mp3")
    _out, err, status = Open3.capture3("ffmpeg", "-y", "-v", "error", "-f", "lavfi", "-i", "sine=frequency=440:duration=7", @music)
    skip "ffmpeg is not available: #{err}" unless status.success?

    @story = stories(:one)
    @story.story_type.update!(render_settings: { "karaoke" => true, "verse_teaching" => true, "cards" => true,
                                                 "card_seconds" => 5, "music" => @music })
    @story.scenes.destroy_all
    @verse = Scene.create!(story: @story, text: "For God so loved the world.")
    @teaching = Scene.create!(story: @story, text: "Jesus tells Nicodemus how much God loves people.")
  end

  teardown { FileUtils.rm_rf(@dir) }

  test "each card gets the next slice of the music, looping a short track" do
    [ @verse, @teaching ].each { |scene| VerseCardAudio.create(scene) }

    durations = [ @verse, @teaching ].map do |scene|
      scene.reload.audio.open { |file| Open3.capture2("ffprobe", "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", file.path).first.to_f }
    end
    durations.each { |seconds| assert_in_delta 5.0, seconds, 0.15 }
  end

  test "a missing music file stops the card with a clear error" do
    @story.story_type.update!(render_settings: @story.story_type.render_settings.merge("music" => "storage/music/nope.mp3"))
    error = assert_raises(VerseCardAudio::MissingMusic) { VerseCardAudio.create(@verse) }
    assert_match "storage/music/nope.mp3", error.message
  end

  test "the audio job uses the music for verse cards, never ElevenLabs" do
    ElevenlabsClient.stub(:create_audio_file, ->(*) { flunk "narrated a verse card" }) do
      VideoEditorClient.stub(:persist_scene_media, {}) do
        CreateSceneAudioJob.perform_now(@verse)
      end
    end
    assert @verse.reload.audio.attached?
  end
end
