# Publishes a SocialStory at its time. Instagram processes the video first,
# so its result comes from CheckInstagramContainerJob; Facebook answers
# directly. Errors are recorded on the story instead of raised, so Sidekiq
# never retries a publish on its own (which could post twice).
class PublishSocialStoryJob < ApplicationJob
  queue_as :default

  def perform(story)
    story.with_lock do
      return unless story.due?
      return story.fail!("Not posted: the studio wasn't running at its time.") if story.too_late?

      story.update!(status: "publishing", attempts: story.attempts + 1)
    end
    account = story.social_account

    if account.instagram?
      container_id = MetaClient.create_instagram_story(ig_user_id: account.external_id, token: account.access_token,
                                                       video_url: story.public_video_url)
      story.update!(container_id: container_id)
      CheckInstagramContainerJob.set(wait: CheckInstagramContainerJob::INTERVAL).perform_later(story)
    else
      result = MetaClient.publish_facebook_video_story(page_id: account.external_id, token: account.access_token,
                                                       video_url: story.public_video_url)
      story.published!(external_id: result[:id], permalink: result[:permalink])
    end
  rescue StandardError => e
    Rails.logger.error("PublishSocialStoryJob story=#{story.id}: #{e.message}")
    story.fail!(e.message)
  end
end
