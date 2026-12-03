# One account a Post is delivered to, with that platform's own result.
class PostTarget < ApplicationRecord
  STATUSES = %w[pending publishing published failed].freeze

  belongs_to :post
  belongs_to :social_account

  enum :status, STATUSES.index_with(&:itself), validate: true

  scope :on_calendar, -> { joins(:post).where.not(posts: { status: %w[pending declined] }) }

  # Time to publish: still waiting, its post approved, and its time here.
  # (No time means it was queued before accounts had their own times.)
  def due?
    pending? && post.status.in?(%w[scheduled publishing]) && (scheduled_at.nil? || scheduled_at <= 1.minute.from_now)
  end

  def movable?
    pending? && post.status.in?(%w[scheduled publishing])
  end

  # Move this account's post to another time (the calendar's drag and drop).
  def reschedule!(at)
    raise ArgumentError, "Only a post that hasn't gone out yet can be moved." unless movable?
    raise ArgumentError, "Pick a time in the future." if at.nil? || at < 1.minute.ago

    transaction do
      update!(scheduled_at: at)
      post.refresh_status!
    end
    enqueue_publish!
  end

  def enqueue_publish!
    PublishTargetJob.set(wait_until: scheduled_at || Time.current).perform_later(self)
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

    update!(status: "pending", error: nil, container_id: nil)
    post.update!(status: "publishing")
    PublishTargetJob.perform_later(self)
  end
end
