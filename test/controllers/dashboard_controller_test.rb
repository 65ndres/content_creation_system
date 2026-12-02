require "test_helper"

class DashboardControllerTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper
  test "stories index" do
    get stories_url
    assert_response :success
    assert_select "h1", "Stories"
  end

  test "new story screen has type source and model selects" do
    get new_story_url
    assert_response :success
    assert_select "select#story_story_type_id"
    assert_select "input[type=checkbox][name='story[source_ids][]']", count: projects(:promesas).sources.count
    assert_select "select#story_image_generation_model"
    assert_select "select#story_video_generation_model"
    assert_select "textarea#source-prompt", count: 0
  end

  test "new source screen has an empty prompt box" do
    get new_source_url
    assert_response :success
    assert_select "textarea#source-prompt"
    assert_select "[data-generate]"
  end

  test "new story type screen has an empty prompt box" do
    get new_story_type_url
    assert_response :success
    assert_select "textarea#story-type-prompt"
    assert_select "[data-generate]"
    assert_select "input#story-type-voice-id"
  end

  test "create story enqueues generation" do
    assert_enqueued_with(job: CreateStoryTextJob) do
      post create_story_url, params: {
        story: {
          story_type_id: story_types(:one).id,
          source_id: sources(:one).id,
          image_generation_model: "lucid",
          video_generation_model: "wan-2.6"
        }
      }
    end

    story = Story.order(:id).last
    assert_redirected_to story_url(story)
    assert_equal "lucid", story.image_generation_model
    assert_equal "wan-2.6", story.video_generation_model
    assert_equal story_types(:one).id, story.story_type_id
    assert_equal sources(:one).id, story.source_id
  end

  test "create with several sources queues one story each and starts only the first" do
    assert_enqueued_jobs 1, only: CreateStoryTextJob do
      assert_difference -> { Story.count }, 2 do
        post create_story_url, params: {
          story: {
            story_type_id: story_types(:one).id,
            source_ids: [ sources(:one).id, sources(:two).id ],
            image_generation_model: "lucid"
          }
        }
      end
    end

    assert_redirected_to stories_url
    first, second = Story.order(:id).last(2)
    assert_equal [ sources(:one).id, sources(:two).id ], [ first.source_id, second.source_id ]
    assert first.queue_running?
    assert second.queue_queued?

    follow_redirect!
    assert_select ".flash", /2 stories queued/
    assert_select ".queue-panel", /Up next/
    assert_select ".pill", /Queued · #1 in line/
  end

  test "create without a source shows an error" do
    assert_no_difference -> { Story.count } do
      post create_story_url, params: { story: { story_type_id: story_types(:one).id, image_generation_model: "lucid" } }
    end

    assert_response :unprocessable_entity
    assert_select ".is-error", /Pick at least one source/
  end

  test "cancel and retry move a story out of and back into the queue" do
    stories(:one).update_columns(queue_state: "queued", queued_at: Time.current)
    stories(:two).update_columns(queue_state: "running", started_at: Time.current)

    post cancel_story_url(stories(:one))
    assert stories(:one).reload.queue_cancelled?

    post retry_story_url(stories(:one))
    assert stories(:one).reload.queue_queued?
  end

  test "a failed story shows why it stopped and offers retry" do
    stories(:one).update_columns(queue_state: "failed", last_error: "Final video render failed")

    get story_url(stories(:one))
    assert_select ".is-error", /Final video render failed/
    assert_select "form[action=?]", retry_story_path(stories(:one))
  end

  test "story show lists the character seed image" do
    stories(:one).update_columns(character_seed_image_url: "https://cdn.leonardo.ai/seed.jpg")

    get story_url(stories(:one))
    assert_response :success
    assert_select "figcaption", text: "Seed image"
    assert_select "img.seed-image[src=?]", "https://cdn.leonardo.ai/seed.jpg"
  end

  test "story show lists scene media" do
    get story_url(stories(:one))
    assert_response :success
    assert_select "h1", /Story ##{stories(:one).id}/
    assert_select ".pill", text: /0 \/ 1 scenes complete/
    assert_select "details[open]"
    assert_select "summary", /Waiting/
    assert_select "form[action=?]", generate_story_videos_path(stories(:one))
    assert_select "form[action=?]", generate_story_scene_video_path(stories(:one), scenes(:one))
    assert_select "form[action=?] button[disabled]", create_story_video_path(stories(:one))
    assert_select "figcaption", text: "Video"
    assert_select "figcaption", text: "Audio"
    assert_select "figcaption", text: "Merged audio + video"
    assert_select "input[name=instruction]"
  end

  test "story show lists narration regenerate form" do
    get story_url(stories(:one))
    assert_response :success
    assert_select "form[action=?]", regenerate_story_scene_audio_path(stories(:one), scenes(:one))
    assert_select "textarea[name=text]", text: scenes(:one).text
    assert_select "button", text: "Regenerate audio"
    assert_select "[data-scenes-toggle]"
  end

  test "story show marks scenes whose narration runs over 15 seconds" do
    scenes(:one).update_columns(audio_too_long: true)

    get story_url(stories(:one))
    assert_response :success
    assert_select ".pill-warn", text: "Long narration"
    assert_select "p.muted", text: /Narration is over 15 seconds/
  end

  test "story show collapses merged scenes" do
    scenes(:one).update_columns(merged_audio_video_url: "https://example.com/merged.mp4")

    get story_url(stories(:one))
    assert_response :success
    assert_select ".pill", text: /1 \/ 1 scenes complete/
    assert_select "details:not([open])"
    assert_select "summary", /Complete/
    assert_select "form[action=?]", regenerate_story_scene_video_path(stories(:one), scenes(:one))
    assert_select "textarea[name=prompt]"
    assert_select "form[action=?] button:not([disabled])", create_story_video_path(stories(:one))
  end

  test "create video enqueues concat when every scene is merged" do
    scenes(:one).update_columns(merged_audio_video_url: "https://example.com/merged.mp4")

    assert_enqueued_with(job: CreateStoryVideoJob, args: [ stories(:one) ]) do
      post create_story_video_url(stories(:one))
    end

    assert_redirected_to story_url(stories(:one))
  end

  test "create video skips when scenes are incomplete" do
    scenes(:one).update_columns(merged_audio_video_url: nil)

    assert_no_enqueued_jobs only: CreateStoryVideoJob do
      post create_story_video_url(stories(:one))
    end

    assert_redirected_to story_url(stories(:one))
  end

  test "generate videos enqueues remaining scenes and skips those with video" do
    story = stories(:one)
    story.update_column(:video_generation_model, "wan-2.6")
    pending_scene = scenes(:one)
    pending_scene.update_columns(
      video_url: nil,
      leonardo_video_url: nil,
      leonardo_video_gen_id: nil
    )
    done_scene = scenes(:two)
    done_scene.update_columns(
      story_id: story.id,
      video_url: "https://example.com/done.mp4",
      leonardo_video_url: nil,
      leonardo_video_gen_id: nil
    )

    assert_enqueued_jobs 1, only: LeonardoCreateSceneVideoJob do
      assert_enqueued_with(job: LeonardoCreateSceneVideoJob, args: [ pending_scene ]) do
        post generate_story_videos_url(story)
      end
    end

    assert_redirected_to story_url(story)
  end

  test "generate videos staggers remaining wan jobs" do
    story = stories(:one)
    story.update_column(:video_generation_model, "wan-2.6")
    first = scenes(:one)
    second = scenes(:two)
    [ first, second ].each do |scene|
      scene.update_columns(
        story_id: story.id,
        video_url: nil,
        leonardo_video_url: nil,
        leonardo_video_gen_id: nil
      )
    end

    freeze_time do
      post generate_story_videos_url(story)

      jobs = enqueued_jobs.select { |job| job[:job] == LeonardoCreateSceneVideoJob }
      assert_equal 2, jobs.size
      scheduled = jobs.filter_map { |job| job[:at] }
      assert_equal 1, scheduled.size
      assert_in_delta 30.seconds.from_now.to_f, scheduled.first, 1
    end
  end

  test "rebuild scene videos enqueues stills assembly" do
    scene = scenes(:one)
    scene.update_columns(
      images_data: [ { "static_url" => "https://cdn.example.com/still.jpg" } ],
      video_url: "https://example.com/old.mp4",
      merged_audio_video_url: "https://example.com/merged.mp4"
    )
    scene.audio.attach(io: StringIO.new("ID3"), filename: "n.mp3", content_type: "audio/mpeg")

    assert_enqueued_with(job: GenerateSceneVideoJob, args: [ scene ]) do
      post rebuild_story_scene_videos_url(stories(:one))
    end

    assert_redirected_to story_url(stories(:one))
    scene.reload
    assert_nil scene.video_url
    assert_nil scene.merged_audio_video_url
  end

  test "story show lists rebuild captions button when stills exist" do
    scenes(:one).update_columns(images_data: [ { "static_url" => "https://cdn.example.com/still.jpg" } ])

    get story_url(stories(:one))
    assert_response :success
    assert_select "form[action=?]", rebuild_story_scene_videos_path(stories(:one))
  end

  test "new story type offers uploaded outro videos as an optional choice" do
    outro = OutroVideo.new(project: projects(:promesas), name: "Gospel closing")
    outro.video.attach(io: file_fixture("outro.mp4").open, filename: "outro.mp4", content_type: "video/mp4")
    outro.save!

    get new_story_type_url

    assert_response :success
    assert_select "select[data-outro-video] option[value='']", text: "None"
    assert_select "select[data-outro-video] option[value=?]", outro.id.to_s, text: "Gospel closing"
    assert_select "a.tab.is-active", text: "Story types"
  end

  test "outro videos tab is highlighted only on its own page" do
    get outro_videos_url

    assert_select "a.tab.is-active", count: 1
    assert_select "a.tab.is-active", text: "Outro videos"
  end

  test "story cards show the first scene still and a hover video once the final video exists" do
    scenes(:one).update_columns(images_data: [ { "static_url" => "https://cdn.leonardo.ai/still-1.jpg" } ])
    stories(:one).update_columns(video_url: "https://cdn.example.com/final.mp4", queue_state: "done")
    scenes(:one).update_columns(merged_audio_video_url: "https://example.com/merged.mp4")

    get stories_url

    assert_select "a.story-card[href=?]", story_path(stories(:one)) do
      assert_select "img[src=?]", "https://cdn.leonardo.ai/still-1.jpg"
      assert_select "video[data-hover-play][src=?][preload=none]", "https://cdn.example.com/final.mp4"
      assert_select ".pill.pill-ready", text: "Final video"
    end
  end

  test "story cards fall back to the seed image, then to the story type name" do
    stories(:one).update_columns(character_seed_image_url: "https://cdn.leonardo.ai/seed.jpg")

    get stories_url

    assert_select "a.story-card[href=?] img[src=?]", story_path(stories(:one)), "https://cdn.leonardo.ai/seed.jpg"
    assert_select "a.story-card[href=?] .story-poster-empty", story_path(stories(:two)), text: "MyString"
    assert_select "a.story-card[href=?] video", story_path(stories(:two)), count: 0
  end

  test "a failed story gets the failed pill" do
    stories(:one).update_columns(queue_state: "failed")

    get stories_url

    assert_select "a.story-card[href=?] .pill.pill-failed", story_path(stories(:one)), text: "Failed"
  end
end
