require "test_helper"

class ApprovalsControllerTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup do
    @story = stories(:one)
    @story.update_columns(video_url: "https://cdn.example.com/final.mp4")
    @post = Post.create!(story: @story, caption: "Is Jesus half God and half man?\n#faith")
  end

  test "approvals lists pending posts with their video, caption and accounts" do
    get approvals_url

    assert_response :success
    assert_select "a.tab.is-active", text: /Approvals/
    assert_select "a.tab .tab-count", text: "1"
    assert_select "#post-#{@post.id}" do
      assert_select "video[src=?]", "https://cdn.example.com/final.mp4"
      assert_select "textarea[name=caption]", text: /half God and half man/
      assert_select "input[name='social_account_ids[]'][checked]", count: 2
      assert_select "input[type=radio][name=when][value=now][checked]"
      assert_select "button", text: "Approve"
    end
  end

  test "approvals points to Settings when no accounts are linked" do
    projects(:promesas).social_accounts.delete_all

    get approvals_url

    assert_select ".empty a[href=?]", project_settings_path
  end

  test "approve now publishes to the picked accounts" do
    freeze_time do
      assert_enqueued_with(job: PublishPostJob, args: [ @post ], at: Time.current) do
        post approve_post_url(@post), params: {
          caption: "Edited caption", when: "now",
          social_account_ids: [ social_accounts(:promesas_instagram).id ]
        }
      end
    end

    assert_redirected_to approvals_url
    @post.reload
    assert @post.scheduled?
    assert_equal "Edited caption", @post.caption
    assert_equal [ "instagram" ], @post.social_accounts.map(&:platform)
  end

  test "approve with a schedule reads the time in the studio's zone" do
    post approve_post_url(@post), params: {
      caption: "Later", when: "schedule", scheduled_at: "2030-01-05T09:30",
      social_account_ids: projects(:promesas).social_account_ids
    }

    expected = Time.find_zone("America/New_York").parse("2030-01-05 09:30")
    assert_equal expected, @post.reload.scheduled_at
    follow_redirect!
    assert_select ".flash", "Scheduled for Jan 5 at 9:30 AM."
    assert_select "#scheduled-title"
  end

  test "approve without an account keeps the edited caption and explains" do
    post approve_post_url(@post), params: { caption: "Kept text", when: "now" }

    follow_redirect!
    assert_select ".flash-alert", "Pick at least one account."
    assert @post.reload.pending?
    assert_equal "Kept text", @post.caption
  end

  test "approve with schedule picked but no time asks for one" do
    post approve_post_url(@post), params: { caption: "x", when: "schedule", social_account_ids: projects(:promesas).social_account_ids }

    follow_redirect!
    assert_select ".flash-alert", /Pick a date and time/
  end

  test "decline, unschedule and redraft" do
    post decline_post_url(@post)
    assert @post.reload.declined?

    @post.update!(status: "scheduled", scheduled_at: 1.day.from_now)
    post unschedule_post_url(@post)
    assert @post.reload.pending?

    assert_enqueued_with(job: DraftPostCaptionJob, args: [ @post ]) { post redraft_post_caption_url(@post) }
    assert_nil @post.reload.caption
  end

  test "recent shows links for published accounts and retry for failed ones" do
    @post.update!(status: "failed")
    @post.post_targets.create!(social_account: social_accounts(:promesas_instagram), status: "published",
                               permalink: "https://www.instagram.com/reel/abc/", published_at: Time.current)
    failed = @post.post_targets.create!(social_account: social_accounts(:promesas_facebook), status: "failed", error: "Meta: Video too long")

    get approvals_url
    assert_select "a[href=?]", "https://www.instagram.com/reel/abc/", text: "View post"
    assert_select ".target-error", text: "Meta: Video too long"

    assert_enqueued_with(job: PublishTargetJob, args: [ failed ]) { post retry_post_target_url(failed) }
    assert failed.reload.pending?
  end

  test "a finished story can be sent to approvals by hand" do
    other = stories(:two)
    other.update_columns(video_url: "https://cdn.example.com/two.mp4")

    get story_url(other)
    assert_select "form[action=?] button", draft_story_post_path(other), text: "Send to approvals"

    assert_difference -> { Post.count }, 1 do
      post draft_story_post_url(other)
    end
    get story_url(other)
    assert_select "a.pill", text: "Post: pending"
  end

  test "another project's posts are out of reach" do
    other_story = Story.create!(story_type: story_types(:tiny_rest_lullaby), source: sources(:tiny_rest_source),
                                defer_pipeline: true, queue_state: "done", video_url: "https://cdn.example.com/t.mp4")
    other_post = Post.create!(story: other_story, caption: "tiny")

    post decline_post_url(other_post)
    assert_response :not_found
    assert other_post.reload.pending?

    get approvals_url
    assert_select "#post-#{other_post.id}", count: 0
  end
end
