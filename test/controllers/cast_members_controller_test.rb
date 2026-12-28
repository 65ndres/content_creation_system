require "test_helper"

class CastMembersControllerTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup do
    story_types(:one).update!(cast_style: "anime")
    @peter = projects(:promesas).cast_members.create!(style: "anime", name: "Peter", aliases: [ "Simon Peter" ],
                                                      look: "a fisherman with curly silver-white hair",
                                                      portrait_image_id: "img-1", portrait_url: "https://cdn.leonardo.ai/peter.jpg")
  end

  test "lists the cast with portraits" do
    get cast_members_url

    assert_response :success
    assert_includes response.body, "https://cdn.leonardo.ai/peter.jpg"
    assert_includes response.body, "Simon Peter"
  end

  test "a new look redraws the portrait; new aliases alone do not" do
    assert_no_enqueued_jobs only: GenerateCastPortraitJob do
      post cast_member_url(@peter), params: { cast_member: { aliases: "Simon Peter, Cephas", look: @peter.look } }
    end
    assert_equal [ "Simon Peter", "Cephas" ], @peter.reload.aliases

    assert_enqueued_with(job: GenerateCastPortraitJob, args: [ @peter ]) do
      post cast_member_url(@peter), params: { cast_member: { aliases: "Cephas", look: "an old fisherman with a white beard" } }
    end
    assert_equal "an old fisherman with a white beard", @peter.reload.look
  end

  test "adding a character draws their portrait" do
    assert_enqueued_with(job: GenerateCastPortraitJob) do
      post cast_members_url, params: { cast_member: { style: "anime", name: "Nicodemus", look: "an older Pharisee with a gray beard" } }
    end
    assert_redirected_to cast_members_url(style: "anime")
  end
end
