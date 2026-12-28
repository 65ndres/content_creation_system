# The project's posting calendar: a week with one row per linked account.
# Drag a post to another day to move it on that account, drag a post waiting
# for approval onto a day to schedule it everywhere, and open any post to
# edit its caption, accounts and times.
class CalendarController < ActionController::Base
  include ProjectScoped
  include PostingHelpers

  layout "dashboard"

  DEFAULT_HOUR = 9 # a post dropped from the tray goes out at 9:00 AM

  def show
    @week_start = week_start
    @days = (0..6).map { |i| @week_start + i.days }
    @accounts = @project.social_accounts.ordered.to_a
    range = @week_start.beginning_of_day..(@week_start + 6.days).end_of_day

    targets = PostTarget.on_calendar.where(social_account: @accounts, scheduled_at: range)
                        .includes(:social_account, post: { story: [ :scenes, :story_type ] })
                        .order(:scheduled_at)
    @cells = targets.group_by { |t| [ t.social_account_id, local_time(t.scheduled_at).to_date ] }
    @story_cells = SocialStory.where(social_account: @accounts, scheduled_at: range).order(:scheduled_at)
                              .group_by { |s| [ s.social_account_id, local_time(s.scheduled_at).to_date ] }
    @tray = Post.for_project(@project).pending.newest_first.includes(story: [ :scenes, :story_type ])
    @today = local_time(Time.current).to_date
  end

  # Drag and drop: one account's post to another day, keeping its time of day.
  def move
    target = PostTarget.joins(post: { story: :story_type }).where(story_types: { project_id: @project.id }).find(params[:id])
    at = time_on(params[:date], local_time(target.scheduled_at || Time.current))
    target.reschedule!(at)
    respond_moved("#{target.social_account.platform_label} moved to #{format_time(at)}.")
  rescue ArgumentError => e
    respond_failed(e.message)
  end

  # Drop a post waiting for approval onto a day: approves it for every linked
  # account at that day's default time.
  def schedule
    post = find_post
    raise ArgumentError, "Only a post waiting for approval can be scheduled from the tray." unless post.pending?

    accounts = @project.social_accounts.ordered.to_a
    if (direct = accounts.find(&:needs_privacy_choice?))
      raise ArgumentError, "TikTok on #{direct.handle} needs a privacy choice. Approve this one from the Approvals page."
    end

    at = time_on(params[:date], time_zone.now.change(hour: DEFAULT_HOUR, min: 0))
    post.approve!(caption: post.caption, accounts: accounts, at: at)
    respond_moved("Scheduled for #{format_time(at)} on #{accounts.map(&:platform_label).uniq.to_sentence}.")
  rescue ArgumentError => e
    respond_failed(e.message)
  end

  def edit
    @post = find_post
    return redirect_to(approvals_path(anchor: "post-#{@post.id}")) if @post.pending?

    load_edit_form
  end

  def update
    @post = find_post
    accounts = @project.social_accounts.where(id: Array(params[:social_account_ids])).to_a
    times = accounts.to_h do |account|
      [ account, parse_local_time(params.dig(:scheduled_at, account.id.to_s)) ]
    end
    @post.schedule!(caption: params[:caption], times: times, privacy: params[:tiktok_privacy]&.to_unsafe_h || {},
                   cover_scene_id: params[:cover_scene_id].presence)
    redirect_to calendar_path(week: local_time(@post.reload.scheduled_at || Time.current).to_date.iso8601), notice: "Post saved."
  rescue ArgumentError => e
    @post.caption = params[:caption] if params[:caption].present?
    flash.now[:alert] = e.message
    load_edit_form
    render :edit, status: :unprocessable_entity
  end

  # Take a scheduled post off the calendar, back to Approvals.
  def unschedule
    find_post.unschedule!
    redirect_to approvals_path, notice: "Moved back to approvals."
  rescue ArgumentError => e
    redirect_to calendar_path, alert: e.message
  end

  private

  def find_post
    Post.for_project(@project).find(params[:id])
  end

  def load_edit_form
    @accounts = @project.social_accounts.ordered.to_a
    @targets = @post.post_targets.includes(:social_account).index_by(&:social_account_id)
  end

  # Monday of the week asked for (?week=2026-12-05 shows that date's week).
  def week_start
    date = Date.iso8601(params[:week].to_s) rescue nil
    (date || local_time(Time.current).to_date).beginning_of_week(:monday)
  end

  # The day dropped on, at the given time of day. A time already past (or
  # about to be) moves to the next quarter hour from now.
  def time_on(date_param, time_of_day)
    date = Date.iso8601(date_param.to_s) rescue nil
    raise ArgumentError, "Pick a day." if date.nil?

    today = local_time(Time.current).to_date
    raise ArgumentError, "That day has passed." if date < today

    at = time_zone.local(date.year, date.month, date.day, time_of_day.hour, time_of_day.min)
    soonest = time_zone.now + 10.minutes
    return at if at >= soonest

    quarter = 15.minutes.to_i
    time_zone.at((soonest.to_i / quarter.to_f).ceil * quarter)
  end

  def format_time(time)
    local_time(time).strftime("%a %b %-d, %-l:%M %p")
  end

  def respond_moved(message)
    respond_to do |format|
      format.json do
        flash[:notice] = message
        render json: { ok: true, message: message }
      end
      format.html { redirect_to calendar_path(week: params[:week]), notice: message }
    end
  end

  def respond_failed(message)
    respond_to do |format|
      format.json { render json: { error: message }, status: :unprocessable_entity }
      format.html { redirect_to calendar_path(week: params[:week]), alert: message }
    end
  end
end
