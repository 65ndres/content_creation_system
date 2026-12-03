require "test_helper"

class PostTest < ActiveJob::TestCase
  setup do
    @story = stories(:one)
    @story.update_columns(video_url: "https://cdn.example.com/final.mp4")
  end

  test "draft_for creates one pending post and drafts its caption" do
    post = nil
    assert_enqueued_with(job: DraftPostCaptionJob) do
      post = Post.draft_for(@story)
    end

    assert post.pending?
    assert_equal @story, post.story
    assert_no_difference -> { Post.count } do
      assert_equal post, Post.draft_for(@story)
    end
  end

  test "draft_for does nothing without a final video or linked accounts" do
    @story.update_columns(video_url: nil)
    assert_nil Post.draft_for(@story)

    @story.update_columns(video_url: "https://cdn.example.com/final.mp4")
    projects(:promesas).social_accounts.delete_all
    assert_nil Post.draft_for(@story)
  end

  test "a story's final video landing drafts a post" do
    @story.update_columns(video_url: nil)

    assert_difference -> { Post.count }, 1 do
      @story.update!(video_url: "/apps/video_editor/story-1/video/output.mp4")
    end
    assert @story.reload.post.pending?
  end

  test "approve now schedules publishing immediately for the picked accounts" do
    post = Post.create!(story: @story, caption: "Draft")
    instagram = social_accounts(:promesas_instagram)

    freeze_time do
      assert_enqueued_with(job: PublishTargetJob, at: Time.current) do
        post.approve!(caption: "  Final caption  ", accounts: [ instagram ])
      end

      assert post.scheduled?
      assert_equal "Final caption", post.caption
      assert_equal Time.current, post.scheduled_at
      assert_equal [ instagram ], post.social_accounts.to_a
    end
  end

  test "approve at a time waits until then and replaces earlier picks" do
    post = Post.create!(story: @story, caption: "Draft")
    post.post_targets.create!(social_account: social_accounts(:promesas_instagram))
    at = 2.days.from_now.change(usec: 0)

    assert_enqueued_with(job: PublishTargetJob, at: at) do
      post.approve!(caption: "Later", accounts: [ social_accounts(:promesas_facebook) ], at: at)
    end
    assert_equal [ social_accounts(:promesas_facebook) ], post.social_accounts.to_a
  end

  test "approve needs an account, a caption and a future time" do
    post = Post.create!(story: @story, caption: "Draft")
    account = social_accounts(:promesas_instagram)

    assert_raises(ArgumentError) { post.approve!(caption: "Hi", accounts: []) }
    assert_raises(ArgumentError) { post.approve!(caption: " ", accounts: [ account ]) }
    assert_raises(ArgumentError) { post.approve!(caption: "Hi", accounts: [ account ], at: 2.hours.ago) }
    assert post.reload.pending?
  end

  test "refresh_status settles once every target is done" do
    post = Post.create!(story: @story, caption: "Hi", status: "publishing")
    ig = post.post_targets.create!(social_account: social_accounts(:promesas_instagram), status: "published", published_at: Time.current)
    fb = post.post_targets.create!(social_account: social_accounts(:promesas_facebook), status: "publishing")

    post.refresh_status!
    assert post.publishing?

    fb.update!(status: "failed", error: "nope")
    post.refresh_status!
    assert post.failed?

    fb.update!(status: "published", published_at: Time.current)
    post.refresh_status!
    assert post.published?
    assert_not_nil post.published_at
    assert ig.reload.published?
  end

  test "the S3 copy is deleted once every platform has posted, and kept while one failed" do
    post = Post.create!(story: @story, caption: "Hi", status: "publishing")
    post.video.attach(io: StringIO.new("video"), filename: "story.mp4", content_type: "video/mp4")
    ig = post.post_targets.create!(social_account: social_accounts(:promesas_instagram), status: "published", published_at: Time.current)
    fb = post.post_targets.create!(social_account: social_accounts(:promesas_facebook), status: "failed", error: "nope")

    assert_no_enqueued_jobs(only: ActiveStorage::PurgeJob) { post.refresh_status! }
    assert post.failed?

    fb.update!(status: "published", published_at: Time.current)
    assert_enqueued_with(job: ActiveStorage::PurgeJob) { post.refresh_status! }
    perform_enqueued_jobs(only: ActiveStorage::PurgeJob)
    assert post.published?
    assert_not post.reload.video.attached?
    assert ig.reload.published?
  end

  test "a purged video is uploaded again when it is needed" do
    @story.update_columns(video_url: file_fixture("outro.mp4").to_s)
    ActiveStorage::Current.url_options = { host: "https://studio.example.com" }
    post = Post.create!(story: @story, caption: "Hi")

    assert_match "studio.example.com", post.public_video_url
    post.video.purge
    assert_match "studio.example.com", post.reload.public_video_url
    assert post.video.attached?
  end

  test "unschedule sends a scheduled post back to approvals" do
    post = Post.create!(story: @story, caption: "Hi", status: "scheduled", scheduled_at: 1.day.from_now)

    post.unschedule!

    assert post.pending?
    assert_nil post.scheduled_at
    assert_raises(ArgumentError) { post.unschedule! }
  end

  test "public_video_url uses a remote final video as-is" do
    post = Post.create!(story: @story)

    assert_equal "https://cdn.example.com/final.mp4", post.public_video_url
    assert_not post.video.attached?
  end

  test "public_video_url uploads a local final video and refuses a missing one" do
    post = Post.create!(story: @story)
    @story.update_columns(video_url: file_fixture("outro.mp4").to_s)
    ActiveStorage::Current.url_options = { host: "https://studio.test" }

    url = post.public_video_url
    assert post.video.attached?
    assert_match %r{\Ahttps://studio.test/}, url

    other = Post.create!(story: stories(:two))
    stories(:two).update_columns(video_url: "/nowhere/output.mp4")
    error = assert_raises(RuntimeError) { other.reload.public_video_url }
    assert_match "missing", error.message
  ensure
    ActiveStorage::Current.reset
  end

  test "declining keeps it out of the queue" do
    post = Post.create!(story: @story)
    post.decline!
    assert post.declined?
    assert_not Post.pending.exists?(post.id)
  end
end
