# Facebook publishes a scheduled post itself. After its time, checks that it
# went live and records the link.
class CheckFacebookScheduledJob < ApplicationJob
  queue_as :default

  INTERVAL = 2.minutes
  MAX_CHECKS = 30 # about an hour

  def perform(target, checks = 0)
    return unless target.publishing? && target.scheduled_on_platform?

    status = MetaClient.facebook_video_status(video_id: target.platform_post_id, token: target.social_account.access_token)
    if status[:published]
      target.update_columns(note: nil)
      target.published!(external_id: target.platform_post_id,
                        permalink: status[:permalink] || "https://www.facebook.com/#{target.platform_post_id}")
    elsif checks + 1 >= MAX_CHECKS
      target.fail!("Facebook hadn't posted it an hour after its time. Check the scheduled posts in Meta Business Suite.")
    else
      self.class.set(wait: INTERVAL).perform_later(target, checks + 1)
    end
  rescue StandardError => e
    Rails.logger.error("CheckFacebookScheduledJob target=#{target.id}: #{e.message}")
    if checks + 1 >= MAX_CHECKS
      target.fail!(e.message)
    else
      self.class.set(wait: INTERVAL).perform_later(target, checks + 1)
    end
  end
end
