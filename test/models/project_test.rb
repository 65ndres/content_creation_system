require "test_helper"

class ProjectTest < ActiveSupport::TestCase
  test "builds the slug from the name" do
    project = Project.create!(name: "Promesas ES")

    assert_equal "promesas-es", project.slug
    assert_equal "promesas-es", project.to_param
  end

  test "names are unique regardless of case" do
    project = Project.new(name: "promesas")

    assert_not project.valid?
    assert_includes project.errors[:name], "has already been taken"
  end

  test "default story type and outro must be the project's own" do
    project = projects(:promesas)
    outro = OutroVideo.new(project: projects(:tiny_rest), name: "Badge")
    outro.video.attach(io: file_fixture("outro.mp4").open, filename: "outro.mp4", content_type: "video/mp4")
    outro.save!

    project.default_story_type = story_types(:tiny_rest_lullaby)
    project.default_outro_video = outro

    assert_not project.valid?
    assert_includes project.errors[:default_story_type], "must be one of this project's story types"
    assert_includes project.errors[:default_outro_video], "must be one of this project's outro videos"
  end

  test "new_story starts from the project defaults" do
    project = projects(:promesas)
    project.update!(
      default_story_type: story_types(:one),
      default_image_generation_model: "lucid",
      default_video_generation_model: "wan-2.6",
      default_auto_produce: false
    )

    story = project.new_story

    assert_equal story_types(:one).id, story.story_type_id
    assert_equal "lucid", story.image_generation_model
    assert_equal "wan-2.6", story.video_generation_model
    assert_not story.auto_produce
  end

  test "new_story falls back to the studio image model" do
    assert_equal LeonardoClient::DEFAULT_IMAGE_MODEL, projects(:tiny_rest).new_story.image_generation_model
  end

  test "stories come through the project's story types" do
    assert_equal Story.where(story_type: projects(:promesas).story_types).sort, projects(:promesas).stories.sort
    assert_empty projects(:tiny_rest).stories
  end

  test "a project with story types cannot be deleted" do
    assert_not projects(:promesas).destroy
    assert Project.exists?(projects(:promesas).id)
  end
end
