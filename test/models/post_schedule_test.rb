require "test_helper"

# Each account a post goes to has its own time (the calendar moves them apart).
class PostScheduleTest < ActiveJob::TestCase
  setup do
    @story = stories(:one)
    @story.update_columns(video_url: "https://cdn.example.com/final.mp4")
    @post = Post.create!(story: @story, caption: "Draft")
    @ig = social_accounts(:promesas_instagram)
    @fb = social_accounts(:promesas_facebook)
  end

  test "approving gives every account the time and its own publish job" do
    at = 2.days.from_now.change(usec: 0)

    assert_enqueued_jobs 2, only: PublishTargetJob do
      @post.approve!(caption: "Go", accounts: [ @ig, @fb ], at: at)
    end
    assert_equal [ at, at ], @post.post_targets.map(&:scheduled_at)
    assert_equal at, @post.scheduled_at
  end

  test "one account moves without the other; the post follows the earliest" do
    at = 2.days.from_now.change(usec: 0)
    @post.approve!(caption: "Go", accounts: [ @ig, @fb ], at: at)
    ig_target = @post.post_targets.find_by!(social_account: @ig)
    earlier = 1.day.from_now.change(usec: 0)

    assert_enqueued_with(job: PublishTargetJob, args: [ ig_target ], at: earlier) { ig_target.reschedule!(earlier) }

    assert_equal earlier, ig_target.reload.scheduled_at
    assert_equal at, @post.post_targets.find_by!(social_account: @fb).scheduled_at
    assert_equal earlier, @post.reload.scheduled_at
    assert_raises(ArgumentError) { ig_target.reschedule!(1.hour.ago) }
  end

  test "a job for an account that was moved later does nothing" do
    @post.approve!(caption: "Go", accounts: [ @fb ], at: 1.hour.from_now)
    target = @post.post_targets.first
    target.reschedule!(3.days.from_now)

    PublishTargetJob.perform_now(target)

    assert target.reload.pending?
    assert @post.reload.scheduled?
  end

  test "an account that went out stays out; the post waits for the next one" do
    @post.approve!(caption: "Go", accounts: [ @ig, @fb ], at: 1.hour.from_now)
    @post.post_targets.find_by!(social_account: @ig).update!(scheduled_at: 1.minute.ago, status: "published", published_at: Time.current)
    later = 3.days.from_now.change(usec: 0)
    @post.post_targets.find_by!(social_account: @fb).reschedule!(later)

    @post.refresh_status!
    assert @post.scheduled?
    assert_equal later, @post.scheduled_at

    published = @post.post_targets.find_by!(social_account: @ig)
    assert_raises(ArgumentError) { published.reschedule!(later) }
    assert_raises(ArgumentError) { @post.unschedule! }

    # Saving without Instagram leaves its published post alone.
    @post.schedule!(caption: "Edited", times: { @fb => later })
    assert published.reload.published?
    assert_equal "Edited", @post.reload.caption
  end

  test "editing drops unchecked accounts and adds new ones at their times" do
    @post.approve!(caption: "Go", accounts: [ @ig ], at: 1.day.from_now)
    fb_at = 2.days.from_now.change(usec: 0)

    @post.schedule!(caption: "Go", times: { @fb => fb_at })

    assert_equal [ @fb ], @post.reload.social_accounts.to_a
    assert_equal fb_at, @post.scheduled_at
    assert_raises(ArgumentError) { @post.schedule!(caption: "Go", times: {}) }
    assert_raises(ArgumentError) { @post.schedule!(caption: "Go", times: { @fb => nil }) }
  end

  test "unscheduling clears every account's time" do
    @post.approve!(caption: "Go", accounts: [ @ig, @fb ], at: 1.day.from_now)

    @post.unschedule!

    assert @post.pending?
    assert @post.post_targets.all? { |t| t.scheduled_at.nil? }
    assert_not @post.post_targets.first.due?
  end
end
