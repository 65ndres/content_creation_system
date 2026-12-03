# Times in the studio's zone and story media, for the Approvals and Calendar
# pages.
module PostingHelpers
  extend ActiveSupport::Concern

  included do
    helper_method :story_poster_url, :story_video_src, :local_time, :time_zone
  end

  private

  def time_zone
    Time.find_zone(Rails.configuration.x.studio_time_zone) || Time.find_zone("UTC")
  end

  def parse_local_time(value)
    value.present? ? time_zone.parse(value.to_s) : nil
  rescue ArgumentError
    nil
  end

  def local_time(time)
    time&.in_time_zone(time_zone)
  end

  def story_video_src(story)
    url = story.video_url.to_s
    return if url.blank?

    url.match?(/\Ahttps?:\/\//i) ? url : story_media_path(story, project: nil)
  end

  def story_poster_url(story)
    still = Array(story.scenes.min_by(&:id)&.images_data).filter_map { |image| image["static_url"].presence }.first
    still || story.character_seed_image_url.presence
  end
end
