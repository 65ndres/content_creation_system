# Publishes a post to one account. Instagram processes the video first, so
# its result comes from CheckInstagramContainerJob; Facebook answers directly.
# Errors are recorded on the target instead of raised, so Sidekiq never
# retries a publish on its own (which could post twice).
class PublishTargetJob < ApplicationJob
  queue_as :default

  def perform(target)
    return unless target.pending?

    target.update!(status: "publishing", attempts: target.attempts + 1)
    account = target.social_account
    post = target.post

    if account.instagram?
      container_id = MetaClient.create_instagram_reel(
        ig_user_id: account.external_id, token: account.access_token,
        video_url: post.public_video_url, caption: post.caption
      )
      target.update!(container_id: container_id)
      CheckInstagramContainerJob.set(wait: CheckInstagramContainerJob::INTERVAL).perform_later(target)
    else
      result = MetaClient.publish_facebook_video(
        page_id: account.external_id, token: account.access_token,
        video_url: post.public_video_url, description: post.caption,
        duration: VideoDuration.seconds(post.story.video_url)
      )
      target.published!(external_id: result[:id], permalink: result[:permalink])
    end
  rescue StandardError => e
    Rails.logger.error("PublishTargetJob target=#{target.id}: #{e.message}")
    target.fail!(e.message)
  end
end
