require "test_helper"
require "minitest/mock"

# Facebook posts go on Facebook's own schedule; Instagram and TikTok are
# published by the studio at their time.
class FacebookSchedulingTest < ActiveJob::TestCase
  setup do
    @story = stories(:one)
    @story.update_columns(video_url: "https://cdn.example.com/final.mp4")
    @post = Post.create!(story: @story, caption: "Hook\n#faith")
    @fb = social_accounts(:promesas_facebook)
    @ig = social_accounts(:promesas_instagram)
    @at = 2.days.from_now.change(usec: 0)
  end

  test "approving queues Facebook's schedule for the Facebook account only" do
    assert_enqueued_jobs 1, only: ScheduleFacebookTargetJob do
      @post.approve!(caption: @post.caption, accounts: [ @fb, @ig ], at: @at)
    end
    assert_enqueued_with(job: ScheduleFacebookTargetJob, args: [ fb_target ])
  end

  test "a post more than 29 days out goes to Facebook once it is inside the window" do
    far = 40.days.from_now.change(usec: 0)
    assert_enqueued_with(job: ScheduleFacebookTargetJob, at: far - 29.days + 1.hour) do
      @post.approve!(caption: @post.caption, accounts: [ @fb ], at: far)
    end
  end

  test "scheduling uploads the video for Facebook's time and runs again only after a change" do
    @post.approve!(caption: @post.caption, accounts: [ @fb ], at: @at)
    calls = []
    fake = ->(**args) { calls << args; "fb-video-#{calls.size}" }

    MetaClient.stub(:schedule_facebook_video, fake) do
      VideoDuration.stub(:seconds, 45.0) do
        ScheduleFacebookTargetJob.perform_now(fb_target)
        ScheduleFacebookTargetJob.perform_now(fb_target) # nothing changed
      end
    end

    assert_equal 1, calls.size
    assert_equal @at, calls.first[:at]
    assert_equal "Hook\n#faith", calls.first[:description]
    assert_equal "fb-video-1", fb_target.platform_post_id
    assert_equal @at, fb_target.platform_scheduled_for
    assert_equal "Scheduled on Facebook.", fb_target.note
  end

  test "a local final video is on S3 before Facebook is given its link" do
    @story.update_columns(video_url: file_fixture("outro.mp4").to_s)
    ActiveStorage::Current.url_options = { host: "https://studio.example.com" }
    @post.approve!(caption: @post.caption, accounts: [ @fb ], at: @at)
    given = nil
    fake = lambda do |video_url:, **|
      given = video_url
      blob = @post.reload.video.blob
      assert blob && blob.service.exist?(blob.key), "the video should be stored before Facebook fetches it"
      "fb-video"
    end

    MetaClient.stub(:schedule_facebook_video, fake) do
      VideoDuration.stub(:seconds, 97.0) { ScheduleFacebookTargetJob.perform_now(fb_target) }
    end

    assert_equal "fb-video", fb_target.reload.platform_post_id, fb_target.note
    assert given.present?
  end

  test "moving a scheduled Facebook post deletes it on Facebook and schedules it again" do
    @post.approve!(caption: @post.caption, accounts: [ @fb ], at: @at)
    fb_target.update!(platform_post_id: "old-video", platform_scheduled_for: @at, platform_digest: fb_target.platform_digest_now)
    later = 3.days.from_now.change(usec: 0)

    fb_target.reschedule!(later)
    calls = []
    MetaClient.stub(:schedule_facebook_video, ->(**args) { calls << args; "new-video" }) do
      VideoDuration.stub(:seconds, 45.0) do
        assert_enqueued_with(job: CancelFacebookScheduleJob, args: [ @fb.id, "old-video" ]) do
          ScheduleFacebookTargetJob.perform_now(fb_target)
        end
      end
    end

    assert_equal later, calls.first[:at]
    assert_equal "new-video", fb_target.reload.platform_post_id
  end

  test "a new caption puts Facebook's copy on the schedule again" do
    @post.approve!(caption: @post.caption, accounts: [ @fb ], at: @at)
    fb_target.update!(platform_post_id: "old-video", platform_scheduled_for: @at, platform_digest: fb_target.platform_digest_now)

    assert_enqueued_with(job: ScheduleFacebookTargetJob, args: [ fb_target ]) do
      @post.schedule!(caption: "New words", times: { @fb => @at })
    end
    assert_not_equal fb_target.reload.platform_digest, fb_target.platform_digest_now
  end

  test "a post going out in under 15 minutes stays with the studio" do
    @post.approve!(caption: @post.caption, accounts: [ @fb ], at: 5.minutes.from_now)

    MetaClient.stub(:schedule_facebook_video, ->(**) { flunk "Facebook shouldn't be asked" }) do
      ScheduleFacebookTargetJob.perform_now(fb_target)
    end
    assert_nil fb_target.platform_post_id
  end

  test "if Facebook refuses, the studio posts it at its time" do
    @post.approve!(caption: @post.caption, accounts: [ @fb ], at: @at)

    MetaClient.stub(:schedule_facebook_video, ->(**) { raise MetaClient::Error, "Meta: Invalid parameter" }) do
      VideoDuration.stub(:seconds, 45.0) { ScheduleFacebookTargetJob.perform_now(fb_target) }
    end

    assert_nil fb_target.reload.platform_post_id
    assert_match(/Couldn't schedule on Facebook.*studio will post it/, fb_target.note)
  end

  test "at its time the studio only checks that Facebook posted it, then records the link" do
    @post.approve!(caption: @post.caption, accounts: [ @fb ], at: @at)
    fb_target.update!(platform_post_id: "fb-video", platform_scheduled_for: @at, platform_digest: "x", note: "Scheduled on Facebook.")

    travel_to(@at) do
      MetaClient.stub(:publish_facebook_video, ->(**) { flunk "would post twice" }) do
        assert_enqueued_with(job: CheckFacebookScheduledJob, args: [ fb_target ]) { PublishTargetJob.perform_now(fb_target) }
      end
      assert fb_target.reload.publishing?

      MetaClient.stub(:facebook_video_status, { published: false, permalink: nil }) do
        assert_enqueued_with(job: CheckFacebookScheduledJob, args: [ fb_target, 1 ]) { CheckFacebookScheduledJob.perform_now(fb_target) }
      end
      MetaClient.stub(:facebook_video_status, { published: true, permalink: "https://www.facebook.com/reel/fb-video" }) do
        CheckFacebookScheduledJob.perform_now(fb_target, 1)
      end
    end

    fb_target.reload
    assert fb_target.published?
    assert_equal "https://www.facebook.com/reel/fb-video", fb_target.permalink
    assert_nil fb_target.note
    assert @post.reload.published?
  end

  test "within 15 minutes of Facebook's time it can't be moved, edited or unscheduled" do
    soon = 12.minutes.from_now.change(usec: 0)
    @post.approve!(caption: @post.caption, accounts: [ @fb ], at: 1.day.from_now)
    fb_target.update!(scheduled_at: soon, platform_post_id: "fb-video", platform_scheduled_for: soon)

    assert_not fb_target.movable?
    assert_raises(ArgumentError) { fb_target.reschedule!(2.days.from_now) }
    assert_raises(ArgumentError) { @post.schedule!(caption: "Changed", times: { @fb => soon }) }
    assert_raises(ArgumentError) { @post.schedule!(caption: @post.caption, times: { @ig => 1.day.from_now }) }
    assert_raises(ArgumentError) { @post.unschedule! }
    assert_nothing_raised { @post.schedule!(caption: @post.caption, times: { @fb => soon, @ig => 1.day.from_now }) }
  end

  test "taking Facebook off a post or unscheduling it cancels it on Facebook" do
    @post.approve!(caption: @post.caption, accounts: [ @fb, @ig ], at: @at)
    fb_target.update!(platform_post_id: "fb-video", platform_scheduled_for: @at)

    assert_enqueued_with(job: CancelFacebookScheduleJob, args: [ @fb.id, "fb-video" ]) do
      @post.schedule!(caption: @post.caption, times: { @ig => @at })
    end

    @post.schedule!(caption: @post.caption, times: { @fb => @at, @ig => @at })
    fb_target.update!(platform_post_id: "fb-video-2", platform_scheduled_for: @at)
    assert_enqueued_with(job: CancelFacebookScheduleJob, args: [ @fb.id, "fb-video-2" ]) { @post.unschedule! }
    assert_nil fb_target.reload.platform_post_id
  end

  test "cancelling deletes the video on Facebook unless it already went live" do
    deleted = []
    MetaClient.stub(:delete_facebook_video, ->(video_id:, token:) { deleted << video_id }) do
      MetaClient.stub(:facebook_video_status, { published: false }) { CancelFacebookScheduleJob.perform_now(@fb.id, "v1") }
      MetaClient.stub(:facebook_video_status, { published: true }) { CancelFacebookScheduleJob.perform_now(@fb.id, "v2") }
    end
    assert_equal [ "v1" ], deleted
  end

  private

  def fb_target
    @post.post_targets.find_by!(social_account: @fb)
  end
end
