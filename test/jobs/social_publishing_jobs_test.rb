require "test_helper"
require "minitest/mock"

class SocialPublishingJobsTest < ActiveJob::TestCase
  setup do
    @story = stories(:one)
    @story.update_columns(video_url: "https://cdn.example.com/final.mp4")
    @post = Post.create!(story: @story, caption: "Hook line\n#faith", status: "scheduled", scheduled_at: 1.minute.ago)
    @ig = @post.post_targets.create!(social_account: social_accounts(:promesas_instagram))
    @fb = @post.post_targets.create!(social_account: social_accounts(:promesas_facebook))
  end

  test "drafting a caption fills it in, or records why it couldn't" do
    post = Post.create!(story: stories(:two))
    stories(:two).update_columns(video_url: "https://cdn.example.com/two.mp4")

    ChatGPTClient.stub(:generate_post_caption, "A new caption") { DraftPostCaptionJob.perform_now(post) }
    assert_equal "A new caption", post.reload.caption

    post.update!(caption: nil)
    ChatGPTClient.stub(:generate_post_caption, ->(_) { raise "OpenAI is down" }) { DraftPostCaptionJob.perform_now(post) }
    assert_nil post.reload.caption
    assert_equal "OpenAI is down", post.caption_error
  end

  test "a rate-limited caption draft is retried instead of left blank" do
    post = Post.create!(story: stories(:two))
    rate_limited = ->(_) { raise "OpenAI: Rate limit reached for requests (rate_limit_exceeded)" }

    assert_enqueued_with(job: DraftPostCaptionJob) do
      ChatGPTClient.stub(:generate_post_caption, rate_limited) { DraftPostCaptionJob.perform_now(post) }
    end
    assert_nil post.reload.caption_error

    no_credits = ->(_) { raise "OpenAI: You have no credits remaining. (credit_balance_exhausted)" }
    assert_no_enqueued_jobs(only: DraftPostCaptionJob) do
      ChatGPTClient.stub(:generate_post_caption, no_credits) { DraftPostCaptionJob.perform_now(post) }
    end
    assert_includes post.reload.caption_error, "no credits remaining"
  end

  test "publishing waits for the scheduled time and skips unscheduled posts" do
    @post.update!(scheduled_at: 1.hour.from_now)
    assert_no_enqueued_jobs(only: PublishTargetJob) { PublishPostJob.perform_now(@post) }
    assert @post.reload.scheduled?

    @post.update!(status: "pending", scheduled_at: nil)
    assert_no_enqueued_jobs(only: PublishTargetJob) { PublishPostJob.perform_now(@post) }
  end

  test "a due post starts publishing to every account" do
    assert_enqueued_jobs 2, only: PublishTargetJob do
      PublishPostJob.perform_now(@post)
    end
    assert @post.reload.publishing?
  end

  test "a missing video fails every account without calling Meta" do
    @story.update_columns(video_url: "/nowhere/output.mp4")

    assert_no_enqueued_jobs(only: PublishTargetJob) { PublishPostJob.perform_now(@post) }
    assert @post.reload.failed?
    assert_match "Video upload failed", @ig.reload.error
  end

  test "instagram creates a reel container and waits for it" do
    @post.update!(status: "publishing")
    calls = []
    create = ->(**args) { calls << args; "container-1" }

    MetaClient.stub(:create_instagram_reel, create) do
      assert_enqueued_with(job: CheckInstagramContainerJob, args: [ @ig ]) { PublishTargetJob.perform_now(@ig) }
    end

    assert @ig.reload.publishing?
    assert_equal "container-1", @ig.container_id
    assert_equal 1, @ig.attempts
    assert_equal({ ig_user_id: "17841400000000001", token: "page-token-promesas",
                   video_url: "https://cdn.example.com/final.mp4", caption: "Hook line\n#faith", cover_url: nil }, calls.first)
  end

  test "instagram and facebook get the post's cover picture" do
    @post.update!(status: "publishing")
    @post.story.scenes.first.update_columns(images_data: [ { "static_url" => "https://cdn.leonardo.ai/cover.jpg" } ])
    covers = []

    MetaClient.stub(:create_instagram_reel, ->(**args) { covers << args[:cover_url]; "container-1" }) do
      PublishTargetJob.perform_now(@ig)
    end
    MetaClient.stub(:publish_facebook_video, ->(**args) { covers << args[:cover_url]; { id: "v1", permalink: nil } }) do
      VideoDuration.stub(:seconds, 42.0) { PublishTargetJob.perform_now(@fb) }
    end

    assert_equal [ "https://cdn.leonardo.ai/cover.jpg" ] * 2, covers
  end

  test "facebook publishes directly and records the link" do
    @post.update!(status: "publishing")
    result = { id: "fbvid-1", permalink: "https://www.facebook.com/reel/fbvid-1" }

    VideoDuration.stub(:seconds, 42.0) do
      MetaClient.stub(:publish_facebook_video, ->(**args) { assert_equal 42.0, args[:duration]; result }) do
        PublishTargetJob.perform_now(@fb)
      end
    end

    assert @fb.reload.published?
    assert_equal "https://www.facebook.com/reel/fbvid-1", @fb.permalink
  end

  test "a Meta error fails that account and is not raised for Sidekiq to retry" do
    @post.update!(status: "publishing")
    MetaClient.stub(:create_instagram_reel, ->(**) { raise MetaClient::Error, "Meta: Invalid token" }) do
      assert_nothing_raised { PublishTargetJob.perform_now(@ig) }
    end

    assert @ig.reload.failed?
    assert_equal "Meta: Invalid token", @ig.error
  end

  test "a finished instagram container is published with its permalink" do
    @ig.update!(status: "publishing", container_id: "container-1")
    @fb.update!(status: "published", published_at: Time.current)
    @post.update!(status: "publishing")

    MetaClient.stub(:instagram_container_status, { code: "FINISHED", detail: "" }) do
      MetaClient.stub(:publish_instagram_container, "media-9") do
        MetaClient.stub(:instagram_permalink, "https://www.instagram.com/reel/abc/") do
          CheckInstagramContainerJob.perform_now(@ig)
        end
      end
    end

    assert @ig.reload.published?
    assert_equal "media-9", @ig.external_id
    assert @post.reload.published?
  end

  test "a container still processing is checked again, and gives up after 15 minutes" do
    @ig.update!(status: "publishing", container_id: "container-1")

    MetaClient.stub(:instagram_container_status, { code: "IN_PROGRESS", detail: "" }) do
      assert_enqueued_with(job: CheckInstagramContainerJob, args: [ @ig, 1 ]) { CheckInstagramContainerJob.perform_now(@ig) }
      CheckInstagramContainerJob.perform_now(@ig, CheckInstagramContainerJob::MAX_POLLS - 1)
    end

    assert @ig.reload.failed?
    assert_match "15 minutes", @ig.error
  end

  test "an instagram processing error fails with Meta's reason" do
    @ig.update!(status: "publishing", container_id: "container-1")

    MetaClient.stub(:instagram_container_status, { code: "ERROR", detail: "Error: 2207026" }) do
      CheckInstagramContainerJob.perform_now(@ig)
    end

    assert_match "2207026", @ig.reload.error
  end

  test "retrying a failed account publishes it again" do
    @ig.update!(status: "failed", error: "boom")
    @post.update!(status: "failed")

    assert_enqueued_with(job: PublishTargetJob, args: [ @ig ]) { @ig.retry! }
    assert @ig.reload.pending?
    assert @post.reload.publishing?
  end
end
