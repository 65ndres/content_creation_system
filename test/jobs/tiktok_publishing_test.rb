require "test_helper"
require "minitest/mock"

class TiktokPublishingTest < ActiveJob::TestCase
  setup do
    @account = projects(:promesas).social_accounts.create!(
      platform: "tiktok", external_id: "open-1", name: "Promesas", username: "promesas.app",
      access_token: "tt-access", token_expires_at: 1.day.from_now, refresh_token: "tt-refresh",
      privacy_options: %w[PUBLIC_TO_EVERYONE SELF_ONLY]
    )
    @story = stories(:one)
    @story.update_columns(video_url: file_fixture("outro.mp4").to_s)
    @post = Post.create!(story: @story, caption: "Hook\n#faith", status: "publishing")
    @target = @post.post_targets.create!(social_account: @account)
  end

  test "an expiring token is refreshed and the refresh token replaced" do
    @account.update!(token_expires_at: 1.minute.from_now)
    tokens = { "access_token" => "new-access", "expires_in" => 86_400, "refresh_token" => "new-refresh", "refresh_expires_in" => 1000 }

    TiktokClient.stub(:refresh, ->(rt) { assert_equal "tt-refresh", rt; tokens }) do
      assert_equal "new-access", @account.fresh_access_token!
    end
    assert_equal "new-refresh", @account.reload.refresh_token
  end

  test "a valid token is used without refreshing" do
    TiktokClient.stub(:refresh, ->(_) { flunk "should not refresh" }) do
      assert_equal "tt-access", @account.fresh_access_token!
    end
  end

  test "a direct-post account needs a privacy choice on approval" do
    @account.update!(post_mode: "direct")
    pending = Post.create!(story: stories(:two), caption: "x")

    error = assert_raises(ArgumentError) { pending.approve!(caption: "x", accounts: [ @account ]) }
    assert_match "Choose who can see", error.message
    assert_raises(ArgumentError) { pending.approve!(caption: "x", accounts: [ @account ], privacy: { @account.id => "FOLLOWER_OF_CREATOR" }) }

    pending.approve!(caption: "x", accounts: [ @account ], privacy: { @account.id.to_s => "SELF_ONLY" })
    assert_equal "SELF_ONLY", pending.post_targets.first.privacy_level
  end

  test "an inbox account needs no privacy choice" do
    pending = Post.create!(story: stories(:two), caption: "x")
    pending.approve!(caption: "x", accounts: [ @account ])
    assert_nil pending.post_targets.first.privacy_level
  end

  test "publishing uploads the local file and waits for TikTok" do
    @target.update!(status: "pending")
    uploaded = nil
    info = { username: "promesas.app", nickname: "Promesas", privacy_options: [], max_duration: 600 }

    TiktokClient.stub(:creator_info, info) do
      VideoDuration.stub(:seconds, 103.0) do
        TiktokClient.stub(:upload_video, ->(**args) { uploaded = args; "pub-1" }) do
          assert_enqueued_with(job: CheckTiktokPublishJob, args: [ @target ]) { PublishTargetJob.perform_now(@target) }
        end
      end
    end

    assert_equal "pub-1", @target.reload.container_id
    assert_equal file_fixture("outro.mp4").to_s, uploaded[:path]
    assert_equal "inbox", uploaded[:mode]
    assert_equal "tt-access", uploaded[:token]
  end

  test "a video over the account's TikTok limit fails before uploading" do
    @target.update!(status: "pending")
    TiktokClient.stub(:creator_info, { max_duration: 60, privacy_options: [] }) do
      VideoDuration.stub(:seconds, 103.0) do
        TiktokClient.stub(:upload_video, ->(**) { flunk "should not upload" }) { PublishTargetJob.perform_now(@target) }
      end
    end

    assert @target.reload.failed?
    assert_match "60 seconds", @target.error
  end

  test "Meta isn't asked for a public URL when only TikTok is picked" do
    @post.update!(status: "scheduled", scheduled_at: 1.minute.ago)
    @target.update!(status: "pending")

    @post.stub(:public_video_url, -> { flunk "no S3 upload for TikTok-only posts" }) do
      assert_enqueued_jobs(1, only: PublishTargetJob) { PublishPostJob.perform_now(@post) }
    end
  end

  test "reaching the inbox counts as done, with a note to finish in TikTok" do
    @target.update!(status: "publishing", container_id: "pub-1")

    TiktokClient.stub(:publish_status, { status: "SEND_TO_USER_INBOX", fail_reason: "", post_ids: [] }) do
      CheckTiktokPublishJob.perform_now(@target)
    end

    assert @target.reload.published?
    assert_match "TikTok inbox", @target.note
    assert @post.reload.published?
  end

  test "a direct post that completes gets its TikTok link" do
    @account.update!(post_mode: "direct")
    @target.update!(status: "publishing", container_id: "pub-1")

    TiktokClient.stub(:publish_status, { status: "PUBLISH_COMPLETE", fail_reason: "", post_ids: [ "7300000000000000001" ] }) do
      CheckTiktokPublishJob.perform_now(@target)
    end

    assert_equal "https://www.tiktok.com/@promesas.app/video/7300000000000000001", @target.reload.permalink
  end

  test "processing is checked again; failures carry TikTok's reason" do
    @target.update!(status: "publishing", container_id: "pub-1")

    TiktokClient.stub(:publish_status, { status: "PROCESSING_UPLOAD", fail_reason: "", post_ids: [] }) do
      assert_enqueued_with(job: CheckTiktokPublishJob, args: [ @target, 1 ]) { CheckTiktokPublishJob.perform_now(@target) }
    end
    TiktokClient.stub(:publish_status, { status: "FAILED", fail_reason: "duration_check_failed", post_ids: [] }) do
      CheckTiktokPublishJob.perform_now(@target)
    end

    assert @target.reload.failed?
    assert_match "duration_check_failed", @target.error
  end
end
