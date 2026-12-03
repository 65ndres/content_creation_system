# Deletes a video waiting on Facebook's schedule. Takes ids, not the target,
# because the target may already be gone. A video that already went live is
# left alone.
class CancelFacebookScheduleJob < ApplicationJob
  queue_as :default

  def perform(social_account_id, video_id)
    account = SocialAccount.find_by(id: social_account_id)
    return if account.nil? || video_id.blank?

    status = MetaClient.facebook_video_status(video_id: video_id, token: account.access_token)
    return if status[:published]

    MetaClient.delete_facebook_video(video_id: video_id, token: account.access_token)
  rescue MetaClient::Error => e
    Rails.logger.error("CancelFacebookScheduleJob video=#{video_id}: #{e.message}")
  end
end
