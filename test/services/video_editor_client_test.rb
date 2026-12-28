require "test_helper"
require "minitest/mock"

class VideoEditorClientTest < ActiveSupport::TestCase
  test "story video payload sends the story type's outro video" do
    outro = OutroVideo.new(project: projects(:promesas), name: "Gospel closing")
    outro.video.attach(io: file_fixture("outro.mp4").open, filename: "outro.mp4", content_type: "video/mp4")
    outro.save!
    story = stories(:one)
    story.story_type.update!(outro_video: outro)

    seen = nil
    fake_url = lambda do |attachment|
      seen = attachment
      "https://files.example/outro.mp4"
    end
    payload = VideoEditorClient.stub(:attached_download_url, fake_url) do
      VideoEditorClient.create_story_video_payload(story)
    end

    assert_equal story.id, payload["story_id"]
    assert_equal "https://files.example/outro.mp4", payload["outro_video_url"]
    assert_equal outro.video.blob, seen.blob
  end

  test "story video payload leaves out the outro when the story type has none" do
    story = stories(:one)
    story.story_type.update!(outro_video: nil)

    payload = VideoEditorClient.create_story_video_payload(story)

    assert_equal({ "story_id" => story.id }, payload)
  end

  test "story type render settings ride along on the merge and story payloads" do
    story = stories(:one)
    story.story_type.update!(output_width: 1080, output_height: 1920, outro_video: nil,
                             render_settings: { "fill_output" => true, "caption_center_y" => 1325, "caption_margin_right" => 140 })
    expected = { "fill_output" => true, "caption_center_y" => 1325, "caption_margin_right" => 140,
                 "output_width" => 1080, "output_height" => 1920 }

    scene = Scene.create!(story: story, text: "Some babies drift off anywhere.")
    merge = VideoEditorClient.send(:merge_audio_video_payload, scene, audio_path: "/tmp/a.mp3")

    assert_equal expected, merge.slice(*expected.keys)
    assert_equal expected.merge("story_id" => story.id), VideoEditorClient.create_story_video_payload(story)
  end

  test "story types without render settings send none" do
    story = stories(:one)
    story.story_type.update!(render_settings: {})
    scene = Scene.create!(story: story, text: "Some babies drift off anywhere.")

    merge = VideoEditorClient.send(:merge_audio_video_payload, scene, audio_path: "/tmp/a.mp3")

    assert_not merge.key?("fill_output")
    assert_not merge.key?("output_width")
  end

  test "karaoke scenes merge without a video and send their word timings" do
    story = stories(:one)
    story.story_type.update!(output_width: 1080, output_height: 1920, render_settings: { "karaoke" => true, "fill_output" => true })
    story.source.update!(text: "Matthew 11:28-30\n\n\"Come to me...\"")
    scene = Scene.create!(story: story, text: "Come to me")
    alignment = { "characters" => %w[C o m e], "character_start_times_seconds" => [ 0, 0.1, 0.2, 0.3 ],
                  "character_end_times_seconds" => [ 0.1, 0.2, 0.3, 0.4 ] }
    scene.audio.attach(io: StringIO.new("ID3"), filename: "n.mp3", content_type: "audio/mpeg",
                       metadata: { "alignment" => alignment })

    sent = nil
    response = Struct.new(:code, :body, :parsed_response) do
      def success? = true
    end.new(200, "", { "body" => { "gen_id" => "abc" } })
    VideoEditorClient.stub(:persist_scene_media, { "audio_path" => "/media/audio.mp3" }) do
      HTTParty.stub(:post, ->(_url, options) { sent = JSON.parse(options[:body]); response }) do
        VideoEditorClient.merge_audio_video(scene)
      end
    end

    assert_equal true, sent["karaoke"]
    assert_nil sent["video_url"]
    assert_equal alignment, sent["word_timings"]
    assert_equal "Matthew 11:28-30", sent["karaoke_reference"]
    assert_equal "abc", scene.reload.merged_audio_video_gen_id
  end
  test "verse + teaching scenes switch heading where the teaching starts" do
    story = stories(:one)
    story.story_type.update!(output_width: 1080, output_height: 1920,
                             render_settings: { "karaoke" => true, "verse_teaching" => true, "karaoke_heading" => "Ignored" })
    story.source.update!(text: "John 3:16\n\nFor God so loved the world.\n\nJesus tells Nicodemus how much God loves people.")
    story.scenes.destroy_all
    scenes = VerseTeachingScript.new(story.source.text).scenes.map { |scene| Scene.create!(story: story, text: scene[:text]) }

    headings = scenes.map { |scene| VideoEditorClient.send(:merge_audio_video_payload, scene, audio_path: "/a.mp3")["karaoke_heading"] }

    assert_equal [ "Verse of the day", "Verse of the day", "Teaching of the day" ], headings
  end

  test "verse cards show every word lit, with the card's heading" do
    story = stories(:one)
    story.story_type.update!(output_width: 1080, output_height: 1920,
                             render_settings: { "karaoke" => true, "verse_teaching" => true, "cards" => true })
    story.source.update!(text: "John 3:16\n\nFor God so loved the world.\n\nJesus tells Nicodemus how much God loves people.")
    story.scenes.destroy_all
    scenes = VerseTeachingScript.new(story.source.text, cards: true).scenes.map { |scene| Scene.create!(story: story, text: scene[:text]) }

    payloads = scenes.map { |scene| VideoEditorClient.send(:merge_audio_video_payload, scene, audio_path: "/a.mp3") }

    assert_equal [ "Verse of the day", "Teaching of the day" ], payloads.map { |p| p["karaoke_heading"] }
    assert payloads.all? { |p| p["karaoke_static"] }
    assert_equal "John 3:16", payloads.first["karaoke_reference"]
  end
end
