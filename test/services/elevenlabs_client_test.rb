require "test_helper"
require "minitest/mock"

class ElevenlabsClientTest < ActiveSupport::TestCase
  test "create audio file flags narration over 15 seconds without rewriting it" do
    scene = scenes(:one)
    scene.update_columns(text: "the island was quiet tonight under the stars", audio_too_long: false)
    calls = []

    ElevenlabsClient.stub(:generate_audio, ->(s) {
      calls << s.text
      [ "ID3long", nil ]
    }) do
      ElevenlabsClient.stub(:audio_duration_seconds, ->(_bytes) { 16.2 }) do
        ElevenlabsClient.stub(:attach_audio, ->(_s, _b, **) { true }) do
          assert_equal "ID3long", ElevenlabsClient.create_audio_file(scene)
        end
      end
    end

    scene.reload
    assert_equal 1, calls.size
    assert_equal "the island was quiet tonight under the stars", scene.text
    assert scene.audio_too_long?
  end

  test "create audio file clears the flag when narration fits in 15 seconds" do
    scene = scenes(:one)
    scene.update_columns(text: "one two three four five six seven eight", audio_too_long: true)

    ElevenlabsClient.stub(:generate_audio, ->(_s) { [ "ID3short", nil ] }) do
      ElevenlabsClient.stub(:audio_duration_seconds, ->(_bytes) { 6.0 }) do
        ElevenlabsClient.stub(:attach_audio, ->(_s, _b, **) { true }) do
          assert_equal "ID3short", ElevenlabsClient.create_audio_file(scene)
        end
      end
    end

    scene.reload
    assert_not scene.audio_too_long?
    assert_equal "one two three four five six seven eight", scene.text
  end

  test "generate audio uses the story type voice id" do
    scene = scenes(:one)
    scene.story.story_type.update!(voice_id: "customVoice123")
    scene.update_columns(text: "hello from the scene")

    captured_url = nil
    response = Struct.new(:code, :body) do
      def success?
        true
      end
    end.new(200, "ID3abc")

    HTTParty.stub(:post, ->(url, _options) {
      captured_url = url
      response
    }) do
      bytes, alignment = ElevenlabsClient.send(:generate_audio, scene)
      assert_equal "ID3abc".b, bytes
      assert_nil alignment
    end

    assert_includes captured_url, "customVoice123"
    assert_not_includes captured_url, "with-timestamps"
  end

  test "karaoke narration is requested with timestamps and keeps the alignment on the audio" do
    scene = scenes(:one)
    scene.story.story_type.update!(render_settings: { "karaoke" => true })
    scene.update_columns(text: "Come to me")
    alignment = {
      "characters" => "Come to me".chars,
      "character_start_times_seconds" => (0...10).map { |i| i * 0.1 },
      "character_end_times_seconds" => (1..10).map { |i| i * 0.1 }
    }
    body = { "audio_base64" => Base64.strict_encode64("ID3timed"), "alignment" => alignment }.to_json
    response = Struct.new(:code, :body) do
      def success?
        true
      end
    end.new(200, body)

    captured = nil
    HTTParty.stub(:post, ->(url, options) {
      captured = [ url, options ]
      response
    }) do
      ElevenlabsClient.stub(:audio_duration_seconds, ->(_bytes) { 1.0 }) do
        assert_equal "ID3timed".b, ElevenlabsClient.create_audio_file(scene)
      end
    end

    assert_includes captured[0], "/with-timestamps"
    assert_equal "application/json", captured[1][:headers][:Accept]
    assert_equal alignment, scene.reload.audio.blob.metadata["alignment"]
  end
end
