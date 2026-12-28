require "test_helper"
require "minitest/mock"

# A post's cover: the story's first scene picture unless another is picked.
class PostCoverTest < ActiveJob::TestCase
  setup do
    @story = stories(:one)
    @story.update_columns(video_url: "https://cdn.example.com/final.mp4")
    @story.scenes.destroy_all
    @first = @story.scenes.create!(text: "One.", ai_image_prompt: [], images_data: [ { "static_url" => "https://cdn.leonardo.ai/one.jpg" } ])
    @blank = @story.scenes.create!(text: "Two.", ai_image_prompt: [], images_data: [])
    @third = @story.scenes.create!(text: "Three.", ai_image_prompt: [], images_data: [ { "static_url" => "https://cdn.leonardo.ai/three.jpg" } ])
    @post = Post.create!(story: @story, caption: "Draft")
    @fb = social_accounts(:promesas_facebook)
  end

  test "the cover is the first scene with a picture until one is picked" do
    assert_equal [ @first, @third ], @post.cover_choices
    assert_equal @first, @post.cover
    assert_equal "https://cdn.leonardo.ai/one.jpg", @post.cover_image_url
  end

  test "approving saves the first scene as the cover, or the one picked" do
    @post.approve!(caption: "Go", accounts: [ @fb ], at: 2.days.from_now)
    assert_equal @first, @post.reload.cover_scene

    other = Post.create!(story: stories(:two), caption: "Draft")
    pick = stories(:two).scenes.create!(text: "Hi.", ai_image_prompt: [], images_data: [ { "static_url" => "https://x/p.jpg" } ])
    other.approve!(caption: "Go", accounts: [ @fb ], at: 2.days.from_now, cover_scene_id: pick.id)
    assert_equal pick, other.reload.cover_scene
  end

  test "a scene from another story can't be the cover" do
    stranger = stories(:two).scenes.create!(text: "No.", ai_image_prompt: [], images_data: [ { "static_url" => "https://x/s.jpg" } ])

    error = assert_raises(ArgumentError) do
      @post.approve!(caption: "Go", accounts: [ @fb ], at: 2.days.from_now, cover_scene_id: stranger.id)
    end
    assert_match "isn't a scene of this story", error.message
    assert_nil @post.reload.cover_scene
  end

  test "a new cover puts the Facebook post on Facebook's schedule again" do
    @post.approve!(caption: "Go", accounts: [ @fb ], at: 2.days.from_now)
    target = @post.post_targets.first
    target.update_columns(platform_post_id: "fb-1", platform_scheduled_for: target.scheduled_at, platform_digest: target.platform_digest_now)

    assert_enqueued_with(job: ScheduleFacebookTargetJob) do
      @post.schedule!(caption: "Go", times: { @fb => target.scheduled_at }, cover_scene_id: @third.id)
    end
    assert_equal "https://cdn.leonardo.ai/three.jpg", @post.reload.cover_image_url
    assert_not_equal target.platform_digest, target.reload.platform_digest_now
  end

  test "saving without picking keeps the cover chosen before" do
    @post.approve!(caption: "Go", accounts: [ @fb ], at: 2.days.from_now, cover_scene_id: @third.id)

    assert_no_enqueued_jobs(only: ScheduleFacebookTargetJob) do
      @post.schedule!(caption: "Go", times: { @fb => @post.post_targets.first.scheduled_at })
    end
    assert_equal @third, @post.reload.cover_scene
  end

  test "TikTok's cover moment is one second into the cover scene" do
    @first.update_columns(merged_audio_video_url: "/v/1.mp4")
    @blank.update_columns(merged_audio_video_url: "/v/2.mp4")
    @third.update_columns(merged_audio_video_url: "/v/3.mp4")
    @post.update!(cover_scene: @third)
    lengths = { "/v/1.mp4" => 4.5, "/v/2.mp4" => 3.0, "/v/3.mp4" => 6.0 }

    VideoDuration.stub(:seconds, ->(path) { lengths[path] }) do
      assert_equal 8_500, @post.cover_timestamp_ms
      lengths["/v/2.mp4"] = nil
      assert_nil @post.cover_timestamp_ms
    end
  end
end
