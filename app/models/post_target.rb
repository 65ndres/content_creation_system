# One account a Post is delivered to, with that platform's own result.
#
# Facebook posts are also scheduled on Facebook itself (platform_post_id):
# the video is uploaded ahead of time and Facebook publishes it, so it shows
# in Meta Business Suite and goes out even if the studio is off. The studio's
# own job at that time then only checks that it went live.
class PostTarget < ApplicationRecord
  STATUSES = %w[pending publishing published failed].freeze

  # Facebook won't change a scheduled post this close to its time.
  PLATFORM_LOCK_WINDOW = 15.minutes

  belongs_to :post
  belongs_to :social_account

  enum :status, STATUSES.index_with(&:itself), validate: true

  scope :on_calendar, -> { joins(:post).where.not(posts: { status: %w[pending declined] }) }

  before_destroy :release_platform_schedule!

  # Time to publish: still waiting, its post approved, and its time here.
  # (No time means it was queued before accounts had their own times.)
  def due?
    pending? && post.status.in?(%w[scheduled publishing]) && (scheduled_at.nil? || scheduled_at <= 1.minute.from_now)
  end

  def movable?
    pending? && post.status.in?(%w[scheduled publishing]) && !platform_locked?
  end

  def scheduled_on_platform?
    platform_post_id.present?
  end

  # Waiting on Facebook and too close to its time to change.
  def platform_locked?
    scheduled_on_platform? && platform_scheduled_for.present? && platform_scheduled_for <= PLATFORM_LOCK_WINDOW.from_now
  end

  # Facebook takes posts scheduled between 10 minutes and 29 days out. Ones
  # sooner are published by the studio; later ones go to Facebook once they
  # are inside the window.
  def schedulable_on_platform?
    social_account.facebook? && scheduled_at.present? &&
      scheduled_at >= (MetaClient::FACEBOOK_SCHEDULE_MIN_LEAD + 5.minutes).from_now &&
      scheduled_at <= MetaClient::FACEBOOK_SCHEDULE_MAX_LEAD.from_now
  end

  # What Facebook should have: this time, the post's caption, and its cover.
  def platform_digest_now
    Digest::SHA256.hexdigest([ scheduled_at&.to_i, post.caption, post.cover_image_url ].join("\u0000"))
  end

  # Move this account's post to another time (the calendar's drag and drop).
  def reschedule!(at)
    if platform_locked?
      raise ArgumentError, "Facebook posts this in a few minutes, so it can't be moved now."
    end
    raise ArgumentError, "Only a post that hasn't gone out yet can be moved." unless movable?
    raise ArgumentError, "Pick a time in the future." if at.nil? || at < 1.minute.ago

    transaction do
      update!(scheduled_at: at)
      post.refresh_status!
    end
    enqueue_publish!
  end

  # The studio's job at this account's time (which publishes it, or checks
  # that Facebook did), and for Facebook, putting it on Facebook's schedule.
  def enqueue_publish!
    PublishTargetJob.set(wait_until: scheduled_at || Time.current).perform_later(self)
    sync_platform_schedule_later
  end

  def sync_platform_schedule_later
    return unless social_account.facebook? && scheduled_at.present?

    opens = scheduled_at - MetaClient::FACEBOOK_SCHEDULE_MAX_LEAD + 1.hour
    ScheduleFacebookTargetJob.set(wait_until: [ opens, Time.current ].max).perform_later(self)
  end

  # Take it off Facebook's schedule (removed, unscheduled or retried).
  def release_platform_schedule!
    return unless scheduled_on_platform?

    CancelFacebookScheduleJob.perform_later(social_account_id, platform_post_id)
    update_columns(platform_post_id: nil, platform_scheduled_for: nil, platform_digest: nil, note: nil) if persisted?
  end

  def fail!(message)
    update!(status: "failed", error: message.to_s.truncate(1000))
    post.refresh_status!
  end

  def published!(external_id:, permalink: nil)
    update!(status: "published", external_id: external_id, permalink: permalink, error: nil, published_at: Time.current)
    post.refresh_status!
  end

  # A failed target goes again; its post becomes "publishing" for the retry.
  def retry!
    raise ArgumentError, "Only a failed post can be retried." unless failed?

    release_platform_schedule!
    update!(status: "pending", error: nil, container_id: nil)
    post.update!(status: "publishing")
    PublishTargetJob.perform_later(self)
  end
end
