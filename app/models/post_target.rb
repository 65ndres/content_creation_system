# One account a Post is delivered to, with that platform's own result.
class PostTarget < ApplicationRecord
  STATUSES = %w[pending publishing published failed].freeze

  belongs_to :post
  belongs_to :social_account

  enum :status, STATUSES.index_with(&:itself), validate: true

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
