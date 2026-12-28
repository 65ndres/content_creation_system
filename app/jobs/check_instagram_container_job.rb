# Instagram downloads and processes the video before it can be published.
# Polls the container until it is FINISHED, then publishes it. Works for a
# PostTarget (reel) or a SocialStory (story): both have the same interface.
class CheckInstagramContainerJob < ApplicationJob
  queue_as :default

  INTERVAL = 20.seconds
  MAX_POLLS = 45 # about 15 minutes

  def perform(target, polls = 0)
    return unless target.publishing? && target.container_id.present?

    account = target.social_account
    status = MetaClient.instagram_container_status(container_id: target.container_id, token: account.access_token)

    case status[:code]
    when "FINISHED"
      media_id = MetaClient.publish_instagram_container(ig_user_id: account.external_id, container_id: target.container_id,
                                                        token: account.access_token)
      permalink = MetaClient.instagram_permalink(media_id: media_id, token: account.access_token) rescue nil
      target.published!(external_id: media_id, permalink: permalink)
    when "ERROR", "EXPIRED"
      target.fail!("Instagram couldn't process the video (#{[ status[:code], status[:detail].presence ].compact.join(': ')}).")
    else
      if polls + 1 >= MAX_POLLS
        target.fail!("Instagram was still processing the video after 15 minutes.")
      else
        self.class.set(wait: INTERVAL).perform_later(target, polls + 1)
      end
    end
  rescue StandardError => e
    Rails.logger.error("CheckInstagramContainerJob target=#{target.id}: #{e.message}")
    target.fail!(e.message)
  end
end
