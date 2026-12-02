require "test_helper"

class ProjectsControllerTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  def tiny_rest_story
    Story.create!(story_type: story_types(:tiny_rest_lullaby), source: sources(:tiny_rest_source), defer_pipeline: true, queue_state: "done")
  end

  test "root opens the first project" do
    get root_url

    assert_redirected_to stories_url(project: Project.order(:id).first.slug)
  end

  test "root opens the project used last" do
    get stories_url(project: "tiny-rest")
    get root_url

    assert_redirected_to stories_url(project: "tiny-rest")
  end

  test "an unknown project is not found" do
    get stories_url(project: "nope")

    assert_response :not_found
  end

  test "the switcher lists every project and marks the open one" do
    get stories_url

    assert_select ".project-switcher a", text: "Promesas"
    assert_select ".project-switcher a", text: "Tiny Rest"
    assert_select ".project-switcher a.is-active", count: 1, text: "Promesas"
    assert_select "a.tab", text: "Settings"
  end

  test "stories index lists only the project's stories" do
    other = tiny_rest_story

    get stories_url
    assert_select "a.story-card[href=?]", story_path(stories(:one))
    assert_select "a.story-card[href=?]", story_path(other, project: "promesas"), count: 0

    get stories_url(project: "tiny-rest")
    assert_select "a.story-card", count: 1
    assert_select "a.story-card[href=?]", story_path(other, project: "tiny-rest")
  end

  test "another project's story is not found" do
    get story_url(tiny_rest_story)

    assert_response :not_found
  end

  test "another project's story type page is not found" do
    get story_type_url(story_types(:tiny_rest_lullaby))

    assert_response :not_found
  end

  test "new story offers only the project's story types and sources" do
    get new_story_url(project: "tiny-rest")

    assert_select "select#story_story_type_id option", text: "Tiny Rest Lullaby"
    assert_select "select#story_story_type_id option", text: "MyString", count: 0
    assert_select "input[name='story[source_ids][]']", count: 1
    assert_select "input[name='story[source_ids][]'][value=?]", sources(:tiny_rest_source).id.to_s
  end

  test "new story starts from the project's defaults" do
    projects(:promesas).update!(default_story_type: story_types(:two), default_video_generation_model: "wan-2.6", default_auto_produce: false)

    get new_story_url

    assert_select "select#story_story_type_id option[selected][value=?]", story_types(:two).id.to_s
    assert_select "select#story_video_generation_model option[selected][value=?]", "wan-2.6"
    assert_select "input[type=checkbox][name='story[auto_produce]'][checked]", count: 0
  end

  test "creating a story ignores sources from another project" do
    assert_no_difference -> { Story.count } do
      post create_story_url, params: {
        story: { story_type_id: story_types(:one).id, source_ids: [ sources(:tiny_rest_source).id ], image_generation_model: "lucid" }
      }
    end

    assert_response :unprocessable_entity
    assert_select ".is-error", /Pick at least one source/
  end

  test "creating a story rejects another project's story type" do
    assert_no_difference -> { Story.count } do
      post create_story_url, params: {
        story: { story_type_id: story_types(:tiny_rest_lullaby).id, source_ids: [ sources(:one).id ], image_generation_model: "lucid" }
      }
    end

    assert_response :unprocessable_entity
    assert_select ".is-error", /Pick one of this project's story types/
  end

  test "new sources and story types land in the open project" do
    post sources_url(project: "tiny-rest"), params: { text: "A unicorn naps" }, as: :json
    assert_equal projects(:tiny_rest), Source.order(:id).last.project

    post story_types_url(project: "tiny-rest"), params: {
      name: "Night Reels", story_prompt_text: "Write.", scenes_json_prompts: "Pairs.",
      image_width: 1024, image_height: 576, output_width: 1080, output_height: 1920
    }, as: :json
    assert_response :success
    assert_equal projects(:tiny_rest), StoryType.order(:id).last.project
  end

  test "new story type is prefilled with the project's voice and outro" do
    outro = OutroVideo.new(project: projects(:promesas), name: "Gospel closing")
    outro.video.attach(io: file_fixture("outro.mp4").open, filename: "outro.mp4", content_type: "video/mp4")
    outro.save!
    projects(:promesas).update!(default_voice_id: "promesasVoice", default_outro_video: outro)

    get new_story_type_url

    assert_select "input#story-type-voice-id[value=?]", "promesasVoice"
    assert_select "select[data-outro-video] option[selected][value=?]", outro.id.to_s
  end

  test "outro videos page lists only the project's outros" do
    outro = OutroVideo.new(project: projects(:tiny_rest), name: "Tiny badge")
    outro.video.attach(io: file_fixture("outro.mp4").open, filename: "outro.mp4", content_type: "video/mp4")
    outro.save!

    get outro_videos_url
    assert_select ".outro-card", count: 0

    get outro_videos_url(project: "tiny-rest")
    assert_select ".outro-card strong", text: "Tiny badge"
  end

  test "settings page shows the project's options" do
    get project_settings_url

    assert_response :success
    assert_select "h1", "Settings"
    assert_select "a.tab.is-active", text: "Settings"
    assert_select "select#settings_default_story_type_id option", text: "MyString", count: 2
    assert_select "select#settings_default_story_type_id option", text: "Tiny Rest Lullaby", count: 0
    assert_select "textarea#settings_caption_style"
  end

  test "saving settings updates the project" do
    post project_settings_url, params: {
      settings: {
        name: "Promesas",
        default_story_type_id: story_types(:one).id,
        default_image_generation_model: "lucid",
        default_video_generation_model: "",
        default_auto_produce: "0",
        default_voice_id: "  voice42 ",
        caption_style: "Warm, short. #faith"
      }
    }

    assert_redirected_to project_settings_url
    project = projects(:promesas).reload
    assert_equal story_types(:one), project.default_story_type
    assert_nil project.default_video_generation_model
    assert_not project.default_auto_produce
    assert_equal "voice42", project.default_voice_id
    assert_equal "Warm, short. #faith", project.caption_style
    follow_redirect!
    assert_select ".flash", "Settings saved."
  end

  test "settings reject another project's story type" do
    post project_settings_url, params: { settings: { default_story_type_id: story_types(:tiny_rest_lullaby).id } }

    assert_response :unprocessable_entity
    assert_select ".is-error", /must be one of this project's story types/
    assert_nil projects(:promesas).reload.default_story_type_id
  end

  test "projects page lists projects and creates a new one" do
    get projects_url
    assert_select ".project-cards strong", text: "Promesas"

    assert_difference -> { Project.count }, 1 do
      post projects_url, params: { new_project: { name: "Promesas ES" } }
    end

    assert_redirected_to project_settings_url(project: "promesas-es")
  end

  test "creating a project with a taken name shows the error" do
    assert_no_difference -> { Project.count } do
      post projects_url, params: { new_project: { name: "Tiny Rest" } }
    end

    assert_response :unprocessable_entity
    assert_select ".is-error", /Name has already been taken/
  end

  test "the rail colors each project with its accent" do
    projects(:tiny_rest).update!(accent_color: "#b8a6e8")

    get stories_url(project: "tiny-rest")

    assert_select "body[style=?]", "--project: #b8a6e8"
    assert_select ".project-link.is-active .project-dot[style=?]", "--dot: #b8a6e8"
  end

  test "settings save the accent color and reject anything but a hex color" do
    post project_settings_url, params: { settings: { accent_color: "#AA33CC" } }
    assert_equal "#aa33cc", projects(:promesas).reload.accent_color

    post project_settings_url, params: { settings: { accent_color: "red; background: url(x)" } }
    assert_response :unprocessable_entity
    assert_select ".is-error", /must be a hex color/
    assert_equal "#aa33cc", projects(:promesas).reload.accent_color
  end

  test "sources page lists the project's sources with their story counts" do
    get sources_url

    assert_response :success
    assert_select "a.tab.is-active", text: "Sources"
    assert_select "a.btn-primary[href=?]", new_source_path, text: "New source"
    assert_select ".story-row", count: projects(:promesas).sources.count
    assert_select ".story-row", text: /tiny_rest|A dragon baby/, count: 0
    assert_select ".story-row .meta", text: /1 story/
  end
end
