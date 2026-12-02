require "open3"

# Length of a video in seconds via ffprobe, or nil when it can't be read.
module VideoDuration
  def self.seconds(path_or_url)
    source = path_or_url.to_s
    return if source.blank?
    return unless source.match?(/\Ahttps?:\/\//i) || File.file?(source)

    out, status = Open3.capture2("ffprobe", "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", source)
    status.success? ? out.to_f.round(2).then { |s| s.positive? ? s : nil } : nil
  rescue Errno::ENOENT
    nil
  end
end
