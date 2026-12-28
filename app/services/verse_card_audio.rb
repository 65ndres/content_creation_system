require "open3"
require "tempfile"

# The sound of a verse card video (StoryType#verse_cards?): each card scene
# gets the next card_seconds of the music file, so the music runs on from the
# verse card into the teaching card. The first slice fades in, the last fades
# out, and a track shorter than the video loops.
class VerseCardAudio
  FADE_IN = 0.5
  FADE_OUT = 1.2

  class MissingMusic < StandardError; end

  # Attaches the scene's slice as its audio and returns the mp3 bytes.
  def self.create(scene)
    story_type = scene.story.story_type
    music = story_type.card_music_path
    raise MissingMusic, "No music for verse cards at #{music}: add the track there or set render_settings \"music\"" unless File.exist?(music)

    seconds = story_type.card_seconds
    position = scene.story.scenes.where("id < ?", scene.id).count
    last = position == scene.story.scenes.count - 1
    bytes = slice(music, start: position * seconds, seconds: seconds, fade_in: position.zero?, fade_out: last)

    scene.audio.attach(io: StringIO.new(bytes), filename: "card-#{scene.id}.mp3", content_type: "audio/mpeg")
    scene.assign_audio_too_long(false)
    scene.save!
    bytes
  end

  # The trim is in the filter chain, before the fades, so the fades are timed
  # from the slice's own start (a looped input needs no seeking).
  def self.slice(music, start:, seconds:, fade_in:, fade_out:)
    filters = [ "atrim=start=#{start}:duration=#{seconds}", "asetpts=PTS-STARTPTS" ]
    filters << "afade=t=in:st=0:d=#{FADE_IN}" if fade_in
    filters << "afade=t=out:st=#{(seconds - FADE_OUT).round(2)}:d=#{FADE_OUT}" if fade_out
    Tempfile.create([ "card", ".mp3" ]) do |out|
      cmd = [ "ffmpeg", "-y", "-v", "error", "-stream_loop", "-1", "-i", music, "-af", filters.join(","),
              "-t", seconds.to_s, "-ac", "2", "-ar", "44100", "-b:a", "192k", out.path ]
      _stdout, stderr, status = Open3.capture3(*cmd)
      raise "ffmpeg could not cut the verse card music: #{stderr.strip}" unless status.success?

      File.binread(out.path)
    end
  end
  private_class_method :slice
end
