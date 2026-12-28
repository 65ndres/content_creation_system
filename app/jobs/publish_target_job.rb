# Runs at an account's scheduled time and publishes the post there. A job for
# an account that was moved, taken off or already handled does nothing.
# Instagram and TikTok process the video first, so their results come from
# CheckInstagramContainerJob and CheckTiktokPublishJob; Facebook answers directly.
# Errors are recorded on the target instead of raised, so Sidekiq never
# retries a publish on its own (which could post twice).
class PublishTargetJob < ApplicationJob
  queue_as :default

  def perform(target)
    target.with_lock do
      return unless target.due?

      target.update!(status: "publishing", attempts: target.attempts + 1)
    end
    account = target.social_account
    post = target.post
    post.refresh_status!

    # Facebook has it on its own schedule and publishes it; just confirm.
    if target.scheduled_on_platform?
      return CheckFacebookScheduledJob.set(wait: 1.minute).perform_later(target)
    end

    if account.tiktok?
      publish_to_tiktok(target, account, post)
    elsif account.instagram?
      container_id = MetaClient.create_instagram_reel(
        ig_user_id: account.external_id, token: account.access_token,
        video_url: post.public_video_url, caption: post.caption, cover_url: post.cover_image_url
      )
      target.update!(container_id: container_id)
      CheckInstagramContainerJob.set(wait: CheckInstagramContainerJob::INTERVAL).perform_later(target)
    else
      result = MetaClient.publish_facebook_video(
        page_id: account.external_id, token: account.access_token,
        video_url: post.public_video_url, description: post.caption,
        duration: VideoDuration.seconds(post.story.video_url), cover_url: post.cover_image_url
      )
      target.published!(external_id: result[:id], permalink: result[:permalink])
    end
  rescue StandardError => e
    Rails.logger.error("PublishTargetJob target=#{target.id}: #{e.message}")
    target.fail!(e.message)
  end

  private

  def publish_to_tiktok(target, account, post)
    token = account.fresh_access_token!
    info = TiktokClient.creator_info(token)
    duration = VideoDuration.seconds(post.story.video_url)
    if info[:max_duration].to_i.positive? && duration.to_f > info[:max_duration]
      raise "TikTok allows #{info[:max_duration]} seconds for this account; the video is #{duration.round} seconds."
    end

    publish_id = post.with_local_video do |path|
      TiktokClient.upload_video(token: token, path: path, mode: account.post_mode,
                                caption: post.caption, privacy_level: target.privacy_level,
                                cover_ms: post.cover_timestamp_ms)
    end
    target.update!(container_id: publish_id)
    CheckTiktokPublishJob.set(wait: CheckTiktokPublishJob::INTERVAL).perform_later(target)
  end
end
