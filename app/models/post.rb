# A finished story on its way to social media. Created as "pending" when the
# final video is ready; nothing is published until it is approved.
#
#   pending → scheduled → publishing → published / failed
#   pending → declined
#
# One caption for every platform. Each account it goes to is a PostTarget.
class Post < ApplicationRecord
  STATUSES = %w[pending scheduled publishing published failed declined].freeze

  belongs_to :story
  has_many :post_targets, dependent: :destroy
  has_many :social_accounts, through: :post_targets
  has_one :project, through: :story
  # The final video copied to S3, so Meta can fetch it from a public URL.
  has_one_attached :video

  enum :status, STATUSES.index_with(&:itself), validate: true

  scope :for_project, ->(project) { joins(story: :story_type).where(story_types: { project_id: project.id }) }
  scope :newest_first, -> { order(created_at: :desc) }

  # Draft a post for a story whose final video just finished, if its project
  # has somewhere to post. Does nothing when the story already has one.
  def self.draft_for(story)
    return if story.video_url.blank?
    return if story.project.nil? || story.project.social_accounts.none?

    post = create_or_find_by!(story: story)
    DraftPostCaptionJob.perform_later(post) if post.previously_new_record? && post.caption.blank?
    post
  end

  # Approve with the chosen accounts, now or at a time. Scheduling enqueues
  # PublishPostJob, which checks the time again before it publishes.
  def approve!(caption:, accounts:, at: nil)
    raise ArgumentError, "Pick at least one account." if accounts.empty?
    raise ArgumentError, "Write a caption first." if caption.to_s.strip.empty?

    publish_at = at.presence || Time.current
    raise ArgumentError, "Pick a time in the future." if at.present? && publish_at < 1.minute.ago

    transaction do
      update!(caption: caption.strip, status: "scheduled", scheduled_at: publish_at, approved_at: Time.current)
      post_targets.where.not(social_account_id: accounts.map(&:id)).delete_all
      accounts.each { |account| post_targets.find_or_create_by!(social_account: account) }
    end
    PublishPostJob.set(wait_until: publish_at).perform_later(self)
  end

  def decline!
    update!(status: "declined")
  end

  # Back to the Approvals queue (a scheduled post that hasn't gone out yet).
  def unschedule!
    raise ArgumentError, "Only a scheduled post can go back to approvals." unless scheduled?

    update!(status: "pending", scheduled_at: nil, approved_at: nil)
  end

  def due?
    scheduled? && scheduled_at.present? && scheduled_at <= 1.minute.from_now
  end

  # Settle the post's status from its targets once none is still running.
  def refresh_status!
    states = post_targets.reload.map(&:status)
    return if states.empty? || states.any? { |s| s.in?(%w[pending publishing]) }

    if states.all?("published")
      update!(status: "published", published_at: post_targets.maximum(:published_at) || Time.current)
    else
      update!(status: "failed")
    end
  end

  # A public URL for the final video. Remote renders are used as-is; local
  # files from video_editor are uploaded to S3 first and served presigned.
  def public_video_url
    source = story.video_url.to_s
    return source if source.match?(/\Ahttps?:\/\//i)

    attach_local_video!(source) unless video.attached?
    video.url(expires_in: 24.hours, disposition: :inline)
  end

  private

  def attach_local_video!(path)
    raise "The final video file is missing (#{path.presence || 'no path'})." unless path.present? && File.file?(path)

    File.open(path, "rb") do |file|
      video.attach(io: file, filename: "story-#{story_id}.mp4", content_type: "video/mp4")
    end
  end
end
