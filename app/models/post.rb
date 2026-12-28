# A finished story on its way to social media. Created as "pending" when the
# final video is ready; nothing is published until it is approved.
#
#   pending → scheduled → publishing → published / failed
#   pending → declined
#
# One caption for every platform. Each account it goes to is a PostTarget.
class Post < ApplicationRecord
  STATUSES = %w[pending scheduled publishing published failed declined].freeze

  belongs_to :story
  # The scene whose picture is the cover; empty means the first scene (see #cover).
  belongs_to :cover_scene, class_name: "Scene", optional: true
  has_many :post_targets, dependent: :destroy
  has_many :social_accounts, through: :post_targets
  has_one :project, through: :story
  # The final video copied to S3, so Meta can fetch it from a public URL.
  has_one_attached :video

  enum :status, STATUSES.index_with(&:itself), validate: true

  scope :for_project, ->(project) { joins(story: :story_type).where(story_types: { project_id: project.id }) }
  scope :newest_first, -> { order(created_at: :desc) }

  # Draft a post for a story whose final video just finished, if its project
  # has somewhere to post. Does nothing when the story already has one.
  def self.draft_for(story)
    return if story.video_url.blank?
    return if story.project.nil? || story.project.social_accounts.none?

    post = create_or_find_by!(story: story)
    DraftPostCaptionJob.perform_later(post) if post.previously_new_record? && post.caption.blank?
    post
  end

  # Approve with the chosen accounts, now or at a time; every account gets
  # the same time. The calendar can move them apart afterwards.
  # privacy: { account_id => TikTok privacy level } for TikTok direct posts,
  # which need one picked for every post.
  def approve!(caption:, accounts:, at: nil, privacy: {}, cover_scene_id: nil)
    raise ArgumentError, "Pick at least one account." if accounts.empty?
    raise ArgumentError, "Pick a time in the future." if at.present? && at < 1.minute.ago

    publish_at = at.presence || Time.current
    schedule!(caption: caption, times: accounts.index_with { publish_at }, privacy: privacy, cover_scene_id: cover_scene_id)
  end

  # The scenes that can be the cover: those with a drawn picture, in order.
  def cover_choices
    story.scenes.sort_by(&:id).select { |scene| scene.still_url.present? }
  end

  # The cover scene: the one picked, or the story's first scene with a picture.
  def cover
    (cover_scene if cover_scene&.still_url.present?) || cover_choices.first
  end

  def cover_image_url
    cover&.still_url
  end

  # Where the cover scene is in the final video, for TikTok's cover frame: one
  # second into the scene (or its middle, if shorter). Nil when a scene's
  # length can't be read.
  def cover_timestamp_ms
    scene = cover or return
    before = story.scenes.sort_by(&:id).take_while { |s| s.id != scene.id }
    lengths = (before + [ scene ]).map { |s| VideoDuration.seconds(s.merged_audio_video_url) }
    return if lengths.any?(&:nil?)

    ((lengths[0...-1].sum + [ 1.0, lengths.last / 2 ].min) * 1000).round
  end

  # Set the caption and when each account gets the post ({ account => time }).
  # Accounts left out are dropped unless they already went out. Each account
  # that is new or moved gets a PublishTargetJob at its time; the job checks
  # the time again, so an earlier job for a moved account does nothing.
  def schedule!(caption:, times:, privacy: {}, cover_scene_id: nil)
    raise ArgumentError, "Write a caption first." if caption.to_s.strip.empty?
    raise ArgumentError, "This post was declined." if declined?

    settled = post_targets.reload.reject(&:pending?)
    raise ArgumentError, "Pick at least one account." if times.empty? && settled.empty?

    privacy = privacy.to_h.transform_keys(&:to_s)
    times.each do |account, at|
      raise ArgumentError, "Pick a time for #{account.platform_label}." if at.blank?
      if account.needs_privacy_choice? && !privacy[account.id.to_s].to_s.in?(account.privacy_choices)
        raise ArgumentError, "Choose who can see the TikTok post on #{account.handle}."
      end
    end

    new_cover = cover_scene_id.present? ? story.scenes.find_by(id: cover_scene_id) : (cover_scene || cover)
    raise ArgumentError, "That cover isn't a scene of this story." if cover_scene_id.present? && new_cover.nil?

    caption_changed = caption.strip != self.caption.to_s
    cover_changed = cover_scene_id.present? && new_cover != cover
    guard_platform_locked!(times, caption_changed || cover_changed)

    moved = []
    transaction do
      update!(caption: caption.strip, approved_at: approved_at || Time.current, cover_scene: new_cover)
      post_targets.pending.where.not(social_account_id: times.keys.map(&:id)).destroy_all
      times.each do |account, at|
        target = post_targets.find_or_initialize_by(social_account: account)
        next unless target.new_record? || target.pending?

        if target.new_record? || target.scheduled_at != at
          raise ArgumentError, "Pick a time in the future for #{account.platform_label}." if at < 1.minute.ago

          moved << target
        end
        target.update!(scheduled_at: at, privacy_level: account.needs_privacy_choice? ? privacy[account.id.to_s] : nil)
      end
      update!(status: "scheduled") if pending?
      refresh_status!
    end
    moved.each(&:enqueue_publish!)
    # Facebook has the old caption or cover: schedule those again with the new one.
    if caption_changed || cover_changed
      (post_targets.reload.select { |t| t.pending? && t.scheduled_on_platform? } - moved).each(&:sync_platform_schedule_later)
    end
    self
  end

  def decline!
    raise ArgumentError, "Only a post waiting for approval can be declined." unless pending?

    update!(status: "declined")
  end

  # Back to the Approvals queue, while nothing has gone out yet.
  def unschedule!
    raise ArgumentError, "Only a scheduled post can go back to approvals." unless scheduled?
    raise ArgumentError, "Part of this post already went out." unless post_targets.reload.all?(&:pending?)

    if post_targets.any?(&:platform_locked?)
      raise ArgumentError, "Facebook posts this in a few minutes, so it can't go back to approvals now."
    end

    transaction do
      post_targets.each do |target|
        target.release_platform_schedule!
        target.update!(scheduled_at: nil)
      end
      update!(status: "pending", scheduled_at: nil, approved_at: nil)
    end
  end

  # Kept for PublishPostJobs queued before accounts had their own times.
  def due?
    scheduled? && scheduled_at.present? && scheduled_at <= 1.minute.from_now
  end

  # Settle the post from its accounts: publishing while one is running,
  # scheduled (at the next account's time) while one is waiting, then
  # published or failed once all are done.
  def refresh_status!
    targets = post_targets.reload.to_a
    return if targets.empty? || pending? || declined?

    waiting = targets.select(&:pending?)
    if targets.any?(&:publishing?)
      update!(status: "publishing") unless publishing?
    elsif waiting.any?
      update!(status: "scheduled", scheduled_at: waiting.filter_map(&:scheduled_at).min || scheduled_at)
    elsif targets.all?(&:published?)
      update!(status: "published", published_at: targets.filter_map(&:published_at).max || Time.current)
      # Every platform has its own copy now; the S3 one was only for them to
      # download. (A retry or later post uploads it again from the local file.)
      video.purge_later if video.attached?
    else
      update!(status: "failed")
    end
  end

  # A public URL for the final video. Remote renders are used as-is; local
  # files from video_editor are uploaded to S3 first and served presigned.
  # A fresh link is made each time a platform needs it (never stored), so
  # its 24 hours only has to cover the platform's download.
  def public_video_url
    source = story.video_url.to_s
    return source if source.match?(/\Ahttps?:\/\//i)

    attach_local_video!(source) unless video.attached?
    video.url(expires_in: 24.hours, disposition: :inline)
  end

  # The final video as a file on disk, for platforms that take an upload
  # (TikTok). Remote renders are downloaded to a temp file first.
  def with_local_video
    source = story.video_url.to_s
    if source.match?(/\Ahttps?:\/\//i)
      Tempfile.create([ "story-#{story_id}", ".mp4" ], binmode: true) do |file|
        response = HTTParty.get(source, stream_body: true, timeout: 300) { |chunk| file.write(chunk) }
        raise "Couldn't download the final video (HTTP #{response.code})." unless response.success?

        file.flush
        yield file.path
      end
    else
      raise "The final video file is missing (#{source.presence || 'no path'})." unless source.present? && File.file?(source)

      yield source
    end
  end

  private

  # A Facebook post minutes from going out can't be moved, dropped or edited.
  def guard_platform_locked!(times, content_changed)
    wanted = times.transform_keys(&:id)
    post_targets.select { |t| t.pending? && t.platform_locked? }.each do |target|
      next if !content_changed && wanted.key?(target.social_account_id) && wanted[target.social_account_id] == target.scheduled_at

      raise ArgumentError, "Facebook posts this in a few minutes, so it can't be changed now."
    end
  end

  def attach_local_video!(path)
    raise "The final video file is missing (#{path.presence || 'no path'})." unless path.present? && File.file?(path)

    # Locked so two accounts publishing at the same moment upload it once. The
    # file stays open until the lock's transaction commits and uploads it.
    File.open(path, "rb") do |file|
      with_lock do
        video.attach(io: file, filename: "story-#{story_id}.mp4", content_type: "video/mp4") unless video.attached?
      end
    end
  end
end
