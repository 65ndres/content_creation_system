# Puts a Facebook post on Facebook's own schedule: uploads the video now for
# Facebook to publish at the account's time. Runs again after a move or a new
# caption; whatever Facebook had before is deleted and uploaded fresh.
#
# If Facebook can't take it (too soon, too far out, or an error), nothing is
# lost: the studio's PublishTargetJob still publishes it at its time.
class ScheduleFacebookTargetJob < ApplicationJob
  queue_as :default
  discard_on ActiveJob::DeserializationError # the account was taken off the post

  def perform(target)
    # Upload the video before taking the lock: Active Storage stores the file
    # when its transaction commits, so inside the lock Facebook would be given
    # a link to a file that isn't on S3 yet.
    video_url = target.post.public_video_url if needs_upload?(target)

    target.with_lock do
      return unless target.pending? && target.post.status.in?(%w[scheduled publishing]) && target.social_account.facebook?
      return if target.platform_locked?
      return if target.scheduled_on_platform? && target.platform_digest == target.platform_digest_now

      target.release_platform_schedule!
      return unless target.schedulable_on_platform? && video_url

      account = target.social_account
      post = target.post
      video_id = MetaClient.schedule_facebook_video(
        page_id: account.external_id, token: account.access_token,
        video_url: video_url, description: post.caption,
        duration: VideoDuration.seconds(post.story.video_url), at: target.scheduled_at,
        cover_url: post.cover_image_url
      )
      target.update!(platform_post_id: video_id, platform_scheduled_for: target.scheduled_at,
                     platform_digest: target.platform_digest_now, note: "Scheduled on Facebook.")
    end
  rescue StandardError => e
    Rails.logger.error("ScheduleFacebookTargetJob target=#{target.id}: #{e.message}")
    target.update_columns(note: "Couldn't schedule on Facebook (#{e.message.truncate(200)}). The studio will post it at its time.")
  end

  private

  def needs_upload?(target)
    target.pending? && target.social_account.facebook? && target.schedulable_on_platform? &&
      !(target.scheduled_on_platform? && target.platform_digest == target.platform_digest_now)
  end
end
