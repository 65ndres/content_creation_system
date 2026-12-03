# Runs at an approved post's scheduled time: uploads the final video to S3 for
# a public URL, then hands each account to PublishTargetJob. A post that was
# unscheduled, rescheduled or already handled is left alone.
class PublishPostJob < ApplicationJob
  queue_as :default

  def perform(post)
    post.with_lock do
      return unless post.due?

      post.update!(status: "publishing")
    end

    begin
      # Meta fetches the video from a public URL; TikTok gets the file uploaded.
      post.public_video_url if post.social_accounts.any? { |account| !account.tiktok? }
    rescue StandardError => e
      Rails.logger.error("PublishPostJob post=#{post.id}: #{e.message}")
      post.post_targets.each { |target| target.update!(status: "failed", error: "Video upload failed: #{e.message}".truncate(1000)) }
      return post.refresh_status!
    end

    post.post_targets.pending.each { |target| PublishTargetJob.perform_later(target) }
  end
end
