# Writes the first caption for a new post from the story's narration and the
# project's caption style. A failure leaves the caption blank to write by hand.
class DraftPostCaptionJob < ApplicationJob
  queue_as :default

  def perform(post)
    return if post.caption.present? || !post.pending?

    caption = ChatGPTClient.generate_post_caption(post.story)
    post.update!(caption: caption.presence, caption_error: caption.blank? ? "The caption came back empty." : nil)
  rescue StandardError => e
    Rails.logger.error("DraftPostCaptionJob post=#{post.id}: #{e.message}")
    post.update_columns(caption_error: e.message.truncate(250), updated_at: Time.current)
  end
end
