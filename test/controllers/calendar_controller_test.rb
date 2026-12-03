require "test_helper"

class CalendarControllerTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup do
    @zone = Time.find_zone("America/New_York")
    @story = stories(:one)
    @story.update_columns(video_url: "https://cdn.example.com/final.mp4")
    @post = Post.create!(story: @story, caption: "Is Jesus half God and half man?\n#faith")
    @ig = social_accounts(:promesas_instagram)
    @fb = social_accounts(:promesas_facebook)
    @friday = @zone.local(2030, 1, 4, 18, 30) # Jan 4, 2030 is a Friday
    @post.approve!(caption: @post.caption, accounts: [ @ig, @fb ], at: @friday)
    @ig_target = @post.post_targets.find_by!(social_account: @ig)
  end

  test "the week shows a row per account with each post on its day" do
    waiting = Post.create!(story: Story.create!(story_type: @story.story_type, source: @story.source, defer_pipeline: true,
                                                queue_state: "done", video_url: "https://cdn.example.com/2.mp4"),
                           caption: "Waiting one")

    get calendar_url(week: "2030-01-02")

    assert_response :success
    assert_select ".tab.is-active", "Calendar"
    assert_select ".week-label", /Dec 31\s+–\s+Jan 6, 2030/
    assert_select ".cal-row[role=row]", 3 # header + Instagram + Facebook
    assert_select ".cal-cell[data-drop-date='2030-01-04'][data-account='#{@ig.id}'] .cal-card", 1 do
      assert_select ".cal-card-time", /6:30 PM/
      assert_select "a.cal-card-title[href=?]", edit_post_path(@post), text: "Is Jesus half God and half man?"
    end
    assert_select ".cal-card[data-move-url=?]", move_post_target_path(@ig_target, week: "2029-12-31")
    assert_select ".cal-tray .cal-card[data-drop-url=?]", calendar_schedule_post_path(waiting, week: "2029-12-31")
  end

  test "dragging to another day keeps the time and moves only that account" do
    assert_enqueued_with(job: PublishTargetJob, args: [ @ig_target ]) do
      post move_post_target_url(@ig_target), params: { date: "2030-01-06" }, as: :json
    end

    assert_response :success
    assert_equal @zone.local(2030, 1, 6, 18, 30), @ig_target.reload.scheduled_at
    assert_equal @friday, @post.post_targets.find_by!(social_account: @fb).scheduled_at
  end

  test "a day in the past or a published post can't take a drop" do
    post move_post_target_url(@ig_target), params: { date: "2020-01-01" }, as: :json
    assert_response :unprocessable_entity
    assert_equal "That day has passed.", response.parsed_body["error"]

    @ig_target.update!(status: "published", published_at: Time.current)
    post move_post_target_url(@ig_target), params: { date: "2030-01-06" }, as: :json
    assert_response :unprocessable_entity
  end

  test "a post waiting for approval dropped on a day goes to every account at 9 AM" do
    waiting = Post.create!(story: Story.create!(story_type: @story.story_type, source: @story.source, defer_pipeline: true,
                                                queue_state: "done", video_url: "https://cdn.example.com/2.mp4"),
                           caption: "Waiting one")

    assert_enqueued_jobs 2, only: PublishTargetJob do
      post calendar_schedule_post_url(waiting), params: { date: "2030-01-05" }, as: :json
    end

    assert_response :success
    waiting.reload
    assert waiting.scheduled?
    assert_equal [ @zone.local(2030, 1, 5, 9) ] * 2, waiting.post_targets.map(&:scheduled_at)
  end

  test "editing sets each account's time and can drop one" do
    get edit_post_url(@post)
    assert_response :success
    assert_select "input[name='scheduled_at[#{@ig.id}]'][value='2030-01-04T18:30']"

    post update_post_url(@post), params: {
      caption: "New words", social_account_ids: [ @ig.id ],
      scheduled_at: { @ig.id.to_s => "2030-01-07T08:15", @fb.id.to_s => "2030-01-08T08:15" }
    }

    assert_redirected_to calendar_url(week: "2030-01-07")
    @post.reload
    assert_equal "New words", @post.caption
    assert_equal [ @ig ], @post.social_accounts.to_a
    assert_equal @zone.local(2030, 1, 7, 8, 15), @post.post_targets.first.scheduled_at
  end

  test "an edit that can't be saved shows why and keeps the text" do
    post update_post_url(@post), params: { caption: "Kept", social_account_ids: [] }

    assert_response :unprocessable_entity
    assert_select ".flash-alert", "Pick at least one account."
    assert_select "textarea#caption", "Kept"
  end

  test "a post still waiting for approval is edited in Approvals" do
    @post.unschedule!
    get edit_post_url(@post)
    assert_redirected_to approvals_url(anchor: "post-#{@post.id}")
  end

  test "another project's posts are out of reach" do
    other_story = Story.create!(story_type: story_types(:tiny_rest_lullaby), source: sources(:tiny_rest_source),
                                defer_pipeline: true, queue_state: "done", video_url: "https://cdn.example.com/t.mp4")
    other = Post.create!(story: other_story, caption: "tiny")

    get edit_post_url(other)
    assert_response :not_found
    post calendar_schedule_post_url(other), params: { date: "2030-01-05" }, as: :json
    assert_response :not_found
  end
end
