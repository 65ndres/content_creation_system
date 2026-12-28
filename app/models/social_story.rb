# A short vertical video posted as a story on one Instagram account or
# Facebook Page. Stories disappear after 24 hours and have no caption.
#
#   pending → publishing → published / failed
#
# Facebook can't hold stories on its own schedule, so the studio publishes
# each one at its time (PublishSocialStoryJob); the studio has to be running.
class SocialStory < ApplicationRecord
  STATUSES = %w[pending publishing published failed].freeze

  # A story this late is dropped instead of posted (e.g. the studio was off),
  # so a "tomorrow at 7" reminder never goes out the day after.
  LATEST = 3.hours

  belongs_to :social_account
  # The video copied to S3, so Meta can fetch it from a public URL.
  has_one_attached :video

  enum :status, STATUSES.index_with(&:itself), validate: true

  validates :title, :video_path, :scheduled_at, presence: true
  validate :posts_to_meta

  # Create one story per account at `at` and queue its publish.
  def self.schedule!(accounts:, video_path:, title:, at:)
    raise ArgumentError, "The video file is missing (#{video_path})." unless File.file?(video_path)
    raise ArgumentError, "Pick a time in the future." if at < 1.minute.ago

    accounts.map do |account|
      create!(social_account: account, video_path: video_path, title: title, scheduled_at: at).tap(&:enqueue_publish!)
    end
  end

  def enqueue_publish!
    PublishSocialStoryJob.set(wait_until: scheduled_at).perform_later(self)
  end

  def due?
    pending? && scheduled_at <= 1.minute.from_now
  end

  def too_late?
    scheduled_at < LATEST.ago
  end

  def public_video_url
    attach_local_video! unless video.attached?
    video.url(expires_in: 24.hours, disposition: :inline)
  end

  def published!(external_id:, permalink: nil)
    update!(status: "published", external_id: external_id, permalink: permalink, error: nil, published_at: Time.current)
  end

  def fail!(message)
    update!(status: "failed", error: message.to_s.truncate(1000))
  end

  private

  def attach_local_video!
    raise "The story video is missing (#{video_path})." unless File.file?(video_path)

    File.open(video_path, "rb") do |file|
      video.attach(io: file, filename: File.basename(video_path), content_type: "video/mp4")
    end
  end

  def posts_to_meta
    return if social_account.nil? || social_account.instagram? || social_account.facebook?

    errors.add(:social_account, "must be Instagram or Facebook")
  end
end
