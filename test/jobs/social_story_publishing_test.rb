require "test_helper"
require "minitest/mock"

class SocialStoryPublishingTest < ActiveJob::TestCase
  setup do
    @file = Tempfile.new([ "reminder", ".mp4" ])
    @file.write("video")
    @file.flush
    @accounts = [ social_accounts(:promesas_instagram), social_accounts(:promesas_facebook) ]
  end

  teardown { @file.close! }

  def schedule(at)
    SocialStory.schedule!(accounts: @accounts, video_path: @file.path, title: "Peter pt 2: tomorrow", at: at)
  end

  test "scheduling makes one story per account and queues each at its time" do
    at = 2.hours.from_now
    stories = nil
    assert_enqueued_jobs 2, only: PublishSocialStoryJob do
      stories = schedule(at)
    end
    assert_equal %w[instagram facebook], stories.map { |s| s.social_account.platform }
    assert stories.all?(&:pending?)
    assert_enqueued_with(job: PublishSocialStoryJob, at: at)
  end

  test "it refuses a missing file, a past time and a TikTok account" do
    assert_raises(ArgumentError) { SocialStory.schedule!(accounts: @accounts, video_path: "/nope.mp4", title: "x", at: 1.hour.from_now) }
    assert_raises(ArgumentError) { schedule(1.hour.ago) }

    tiktok = SocialAccount.new(platform: "tiktok")
    story = SocialStory.new(social_account: tiktok, video_path: @file.path, title: "x", scheduled_at: 1.hour.from_now)
    assert_not story.valid?
  end

  test "instagram stories are created as STORIES containers and published once processed" do
    story = schedule(1.hour.from_now).first
    story.update_columns(scheduled_at: 1.minute.ago)
    created = nil
    create = ->(**args) { created = args; "container-1" }

    story.stub(:public_video_url, "https://s3.example.com/r.mp4") do
      MetaClient.stub(:create_instagram_story, create) do
        assert_enqueued_with(job: CheckInstagramContainerJob) { PublishSocialStoryJob.perform_now(story) }
      end
    end
    assert_equal "https://s3.example.com/r.mp4", created[:video_url]
    assert story.reload.publishing?
    assert_equal "container-1", story.container_id

    MetaClient.stub(:instagram_container_status, { code: "FINISHED", detail: "" }) do
      MetaClient.stub(:publish_instagram_container, "media-9") do
        MetaClient.stub(:instagram_permalink, "https://instagram.com/stories/x/9") do
          CheckInstagramContainerJob.perform_now(story)
        end
      end
    end
    assert story.reload.published?
    assert_equal "media-9", story.external_id
  end

  test "facebook stories publish directly" do
    story = schedule(1.hour.from_now).last
    story.update_columns(scheduled_at: 1.minute.ago)

    story.stub(:public_video_url, "https://s3.example.com/r.mp4") do
      MetaClient.stub(:publish_facebook_video_story, { id: "post-5", permalink: "https://facebook.com/stories/1" }) do
        PublishSocialStoryJob.perform_now(story)
      end
    end
    assert story.reload.published?
    assert_equal "post-5", story.external_id
  end

  test "a story that isn't due, already handled, or hours late is not posted" do
    early, late = schedule(1.hour.from_now)
    called = false
    boom = ->(**) { called = true; raise "should not be called" }

    MetaClient.stub(:publish_facebook_video_story, boom) do
      MetaClient.stub(:create_instagram_story, boom) do
        PublishSocialStoryJob.perform_now(early)
        assert early.reload.pending?

        late.update_columns(scheduled_at: 5.hours.ago)
        PublishSocialStoryJob.perform_now(late)
        assert late.reload.failed?
        assert_includes late.error, "wasn't running"

        PublishSocialStoryJob.perform_now(late) # already handled
      end
    end
    assert_not called
  end

  test "a Meta error fails the story instead of raising" do
    story = schedule(1.hour.from_now).last
    story.update_columns(scheduled_at: 1.minute.ago)
    story.stub(:public_video_url, "https://s3.example.com/r.mp4") do
      MetaClient.stub(:publish_facebook_video_story, ->(**) { raise MetaClient::Error, "Meta: nope" }) do
        PublishSocialStoryJob.perform_now(story)
      end
    end
    assert story.reload.failed?
    assert_equal "Meta: nope", story.error
  end
end
