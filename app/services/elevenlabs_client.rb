require "base64"
require "stringio"
require "tempfile"

class ElevenlabsClient
  MODEL_ID     = "eleven_multilingual_v2"
  # Scenes are timed to their narration, so length is informational only.
  # Narration text is never rewritten (Scripture must stay verbatim).
  LONG_AUDIO_WARNING_SECONDS = 15.0

  # ElevenLabs refused the request for now (HTTP 429: too many requests at once
  # for the plan, or too many per minute). CreateSceneAudioJob retries it.
  class RateLimited < StandardError; end

  def self.create_audio_file(scene)
    if scene.text.blank?
      Rails.logger.error("ElevenlabsClient create_audio_file skipped scene=#{scene.id}: blank text")
      return
    end

    bytes, alignment = generate_audio(scene)
    return if bytes.blank?

    duration = audio_duration_seconds(bytes)
    Rails.logger.info("ElevenlabsClient audio duration=#{duration} scene=#{scene.id}")

    attach_audio(scene, bytes, alignment: alignment)
    assign_audio_too_long!(scene, duration > LONG_AUDIO_WARNING_SECONDS)
    bytes
  end

  # Returns [mp3 bytes, alignment]. Captions-only (karaoke) scenes ask for the
  # character timings too, so their captions can follow the voice word by word.
  def self.generate_audio(scene)
    timestamps = scene.captions_only?
    headers                  = {}
    headers[:"Accept"]       = timestamps ? "application/json" : "audio/mpeg"
    headers[:"Content-Type"] = "application/json"
    headers[:"xi-api-key"]   = ENV["ELEVENLABS_KEY"]

    data             = {}
    data[:text]      = scene.text
    data[:model_id]  = MODEL_ID
    # Previous narration keeps intonation continuous across scene boundaries,
    # so the story reads as one voice-over instead of separate clips.
    # next_text is deliberately not sent: the model sometimes speaks its first
    # words, leaking the next scene's narration into this scene's audio.
    previous_text = previous_narration(scene)
    data[:previous_text] = previous_text if previous_text.present?

    options           = {}
    options[:headers] = headers
    options[:body]    = data.to_json

    res  = HTTParty.post(tts_endpoint(voice_id_for(scene), timestamps: timestamps), options)
    body = res.body.to_s
    bytes, alignment = timestamps ? timed_audio(body) : [ body.b, nil ]

    if res.code.to_i == 429
      Rails.logger.warn("ElevenlabsClient rate limited scene=#{scene.id} body=#{body.slice(0, 200)}")
      raise RateLimited, "ElevenLabs rate limited scene #{scene.id}"
    end
    unless res.success? && mpeg_audio?(bytes)
      Rails.logger.error(
        "ElevenlabsClient create_audio_file failed scene=#{scene.id} status=#{res.code} body=#{body.slice(0, 500)}"
      )
      return
    end

    [ bytes, alignment ]
  end
  private_class_method :generate_audio

  # The with-timestamps response: base64 audio plus per-character start/end times.
  def self.timed_audio(body)
    data = JSON.parse(body)
    [ Base64.decode64(data["audio_base64"].to_s).b, data["alignment"].presence ]
  rescue JSON::ParserError
    [ nil, nil ]
  end
  private_class_method :timed_audio

  def self.previous_narration(scene)
    Scene.where(story_id: scene.story_id).where("id < ?", scene.id)
         .order(:id).last(2).map(&:text).join(" ").strip
  end
  private_class_method :previous_narration

  def self.assign_audio_too_long!(scene, value)
    Scene.refresh_audio_too_long_column!
    return unless Scene.column_names.include?("audio_too_long")

    Scene.where(id: scene.id).update_all(audio_too_long: value, updated_at: Time.current)
  end
  private_class_method :assign_audio_too_long!

  def self.attach_audio(scene, body, alignment: nil)
    file_name = "story-#{scene.story_id}-scene-#{scene.id}-#{rand(10)}.mp3"
    io        = StringIO.new(body)
    io.set_encoding(Encoding::BINARY)
    io.rewind

    scene.audio.attach(
      io:           io,
      filename:     file_name,
      content_type: "audio/mpeg",
      identify:     false,
      metadata:     alignment.present? ? { "alignment" => alignment } : {}
    )
  end
  private_class_method :attach_audio

  def self.voice_id_for(scene)
    scene.story&.story_type&.voice_id.presence || StoryType::DEFAULT_VOICE_ID
  end
  private_class_method :voice_id_for

  def self.tts_endpoint(voice_id, timestamps: false)
    path = timestamps ? "#{voice_id}/with-timestamps" : voice_id
    "https://api.elevenlabs.io/v1/text-to-speech/#{path}?output_format=mp3_44100_128"
  end
  private_class_method :tts_endpoint

  def self.audio_duration_seconds(bytes)
    return 0 if bytes.blank?

    Tempfile.create([ "scene-audio", ".mp3" ]) do |file|
      file.binmode
      file.write(bytes)
      file.flush
      raw = IO.popen(
        [ "ffprobe", "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", file.path ],
        err: File::NULL,
        &:read
      )
      raw.to_f
    end
  rescue Errno::ENOENT => e
    Rails.logger.error("ElevenlabsClient audio_duration_seconds missing ffprobe: #{e.message}")
    0
  end
  private_class_method :audio_duration_seconds

  def self.mpeg_audio?(body)
    return false if body.blank?

    header = body.byteslice(0, 3).to_s
    return true if header.start_with?("ID3")
    return false if header.bytesize < 2

    bytes = header.bytes
    bytes[0] == 0xFF && (bytes[1] & 0xE0) == 0xE0
  end
  private_class_method :mpeg_audio?
end
