# TikTok processes an upload before it shows up. Checks the publish status
# until it reaches the creator's inbox (drafts) or is posted (direct).
class CheckTiktokPublishJob < ApplicationJob
  queue_as :default

  INTERVAL = 15.seconds
  MAX_CHECKS = 60 # about 15 minutes

  def perform(target, checks = 0)
    return unless target.publishing? && target.container_id.present?

    account = target.social_account
    status = TiktokClient.publish_status(token: account.fresh_access_token!, publish_id: target.container_id)

    case status[:status]
    when "SEND_TO_USER_INBOX"
      target.update!(note: "In the TikTok inbox. Open TikTok to finish and post it.")
      target.published!(external_id: target.container_id)
    when "PUBLISH_COMPLETE"
      post_id = status[:post_ids].first
      permalink = post_id && account.username.present? ? "https://www.tiktok.com/@#{account.username}/video/#{post_id}" : nil
      target.update!(note: account.post_mode == "inbox" ? "Posted from the TikTok app." : nil)
      target.published!(external_id: post_id || target.container_id, permalink: permalink)
    when "FAILED"
      target.fail!("TikTok couldn't post the video (#{status[:fail_reason].presence || 'no reason given'}).")
    else
      if checks + 1 >= MAX_CHECKS
        target.fail!("TikTok was still processing the video after 15 minutes.")
      else
        self.class.set(wait: INTERVAL).perform_later(target, checks + 1)
      end
    end
  rescue StandardError => e
    Rails.logger.error("CheckTiktokPublishJob target=#{target.id}: #{e.message}")
    target.fail!(e.message)
  end
end
