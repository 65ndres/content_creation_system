# The project's publishing queue: approve or decline drafted posts, schedule
# them, and see what went out (with links) or failed (with a retry).
class ApprovalsController < ActionController::Base
  include ProjectScoped

  layout "dashboard"
  helper_method :story_poster_url, :story_video_src, :local_time

  def index
    posts = Post.for_project(@project).includes(story: [ :story_type, :scenes ], post_targets: :social_account)
    @pending   = posts.pending.newest_first
    @scheduled = posts.where(status: %w[scheduled publishing]).order(:scheduled_at)
    @recent    = posts.where(status: %w[published failed]).order(updated_at: :desc).limit(20)
    @accounts  = @project.social_accounts.ordered
  end

  # Send a finished story to the queue by hand (older stories, or a project
  # that linked its accounts after the video was made).
  def draft
    story = @project.stories.find(params[:story_id])
    return redirect_to(story_path(story), alert: "This story has no final video yet.") if story.video_url.blank?
    return redirect_to(project_settings_path, alert: "Link a Facebook Page or Instagram account first.") if @project.social_accounts.none?

    Post.draft_for(story)
    redirect_to approvals_path(anchor: "post-#{story.post&.id}"), notice: "Story ##{story.id} is waiting for approval."
  end

  def approve
    post = find_post
    accounts = @project.social_accounts.where(id: Array(params[:social_account_ids]))
    at = params[:when] == "schedule" ? parse_local_time(params[:scheduled_at]) : nil
    if params[:when] == "schedule" && at.nil?
      return redirect_to(approvals_path(anchor: "post-#{post.id}"), alert: "Pick a date and time to schedule it.")
    end

    privacy = params.fetch(:tiktok_privacy, {}).to_unsafe_h
    post.approve!(caption: params[:caption], accounts: accounts.to_a, at: at, privacy: privacy)
    notice = at ? "Scheduled for #{local_time(at).strftime('%b %-d at %-l:%M %p')}." : "Publishing now."
    redirect_to approvals_path, notice: notice
  rescue ArgumentError => e
    post.update_column(:caption, params[:caption]) if post&.pending? && params[:caption].present?
    redirect_to approvals_path(anchor: "post-#{post&.id}"), alert: e.message
  end

  def decline
    find_post.decline!
    redirect_to approvals_path, notice: "Declined. It won't be posted."
  end

  def unschedule
    find_post.unschedule!
    redirect_to approvals_path, notice: "Moved back to approvals."
  rescue ArgumentError => e
    redirect_to approvals_path, alert: e.message
  end

  def redraft_caption
    post = find_post
    post.update!(caption: nil, caption_error: nil)
    DraftPostCaptionJob.perform_later(post)
    redirect_to approvals_path(anchor: "post-#{post.id}"), notice: "Writing a new caption. Refresh in a few seconds."
  end

  def retry_target
    target = PostTarget.joins(post: { story: :story_type }).where(story_types: { project_id: @project.id }).find(params[:id])
    target.retry!
    redirect_to approvals_path, notice: "Trying #{target.social_account.platform_label} again."
  rescue ArgumentError => e
    redirect_to approvals_path, alert: e.message
  end

  private

  def find_post
    Post.for_project(@project).find(params[:id])
  end

  def time_zone
    Time.find_zone(Rails.configuration.x.studio_time_zone) || Time.find_zone("UTC")
  end

  def parse_local_time(value)
    value.present? ? time_zone.parse(value.to_s) : nil
  rescue ArgumentError
    nil
  end

  def local_time(time)
    time&.in_time_zone(time_zone)
  end

  def story_video_src(story)
    url = story.video_url.to_s
    return if url.blank?

    url.match?(/\Ahttps?:\/\//i) ? url : story_media_path(story, project: nil)
  end

  def story_poster_url(story)
    still = Array(story.scenes.min_by(&:id)&.images_data).filter_map { |image| image["static_url"].presence }.first
    still || story.character_seed_image_url.presence
  end
end
