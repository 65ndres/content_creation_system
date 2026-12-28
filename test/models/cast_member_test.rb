require "test_helper"
require "minitest/mock"

class CastMemberTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup do
    @project = projects(:promesas)
    @type = story_types(:one)
    @type.update!(cast_style: "anime", cast: [ { "name" => "the praying woman", "physical_description" => "a woman in lavender" } ])
    add = ->(name, aliases, look) { @project.cast_members.create!(style: "anime", name: name, aliases: aliases, look: look, portrait_image_id: "img-#{name.parameterize}", portrait_url: "https://cdn.leonardo.ai/#{name.parameterize}.jpg") }
    @jesus = add.("Jesus", [ "Christ" ], "Jesus with long wavy brown hair")
    @peter = add.("Peter", [ "Simon Peter", "Cephas" ], "a fisherman with curly silver-white hair")
    @john = add.("John the Apostle", [ "John" ], "a beardless young man")
    @baptist = add.("John the Baptist", [ "John", "the Baptist" ], "a wild-haired man in camel hair")
  end

  test "a scene names cast members by name or alias, in order, but never by a shared alias" do
    members = @project.cast_members.styled("anime").to_a

    assert_equal [ @peter, @jesus ], CastMember.named_in("Simon Peter kneels before Jesus by the boat.", members)
    assert_equal [ @baptist ], CastMember.named_in("John the Baptist points; John looks on.", members)
    assert_empty CastMember.named_in("John walks to the river.", members)
  end

  test "the adult Jesus portrait is never sent for the baby or the boy Jesus" do
    members = @project.cast_members.styled("anime").to_a

    assert_empty CastMember.named_in("Mary holds the newborn Jesus, a baby wrapped in cloths.", members)
    assert_empty CastMember.named_in("The boy Jesus sits among the teachers.", members)
    assert_empty CastMember.named_in("Jesus as a newborn baby lies in the manger.", members)
    assert_equal [ @jesus ], CastMember.named_in("Jesus calms the storm.", members)
  end

  test "a story picks the cast members its text mentions, and the shared look wins" do
    cast = @type.full_cast("Simon Peter and the praying woman listen to Jesus.")

    assert_equal [ "the praying woman", "Jesus", "Peter" ], cast.map { |c| c["name"] }
    assert_equal "a fisherman with curly silver-white hair", cast.last["physical_description"]
  end

  test "a type without a cast style has no shared cast" do
    @type.update!(cast_style: nil)
    assert_empty @type.cast_members
    assert_equal [ "the praying woman" ], @type.full_cast("the praying woman prays").map { |c| c["name"] }
  end

  test "nano banana scenes send the named characters' portraits as image references" do
    story = stories(:one)
    payload = nil
    prompt, references = LeonardoClient.send(:with_cast_references, "Peter hands Jesus a fish.", story, LeonardoClient::NANO_BANANA_2_MODEL)
    payload = LeonardoClient.send(:image_generation_payload, LeonardoClient::NANO_BANANA_2_MODEL, prompt, story.story_type, references: references)

    assert_equal [ "img-peter", "img-jesus" ], payload.dig("parameters", "guidances", "image_reference").map { |r| r.dig("image", "id") }
    assert_includes payload.dig("parameters", "prompt"), "Reference image 1 is Peter: a fisherman with curly silver-white hair"
    assert_includes payload.dig("parameters", "prompt"), "Reference image 2 is Jesus"
  end

  test "a story type's style examples fill the reference slots the characters leave" do
    story = stories(:one)
    story.story_type.update!(style_reference_ids: %w[style-a style-b style-c])
    prompt, references = LeonardoClient.send(:with_cast_references, "Peter hands Jesus a fish.", story, LeonardoClient::NANO_BANANA_2_MODEL)

    assert_equal %w[img-peter img-jesus style-a style-b style-c], references.map { |r| r.dig("image", "id") }
    assert_equal %w[GENERATED GENERATED UPLOADED UPLOADED UPLOADED], references.map { |r| r.dig("image", "type") }
    assert_includes prompt, "Reference images 3 to 5 are style examples"

    prompt, references = LeonardoClient.send(:with_cast_references, "A quiet sea at dawn.", story, LeonardoClient::NANO_BANANA_2_MODEL)
    assert_equal %w[style-a style-b style-c], references.map { |r| r.dig("image", "id") }
    assert_includes prompt, "Reference images 1 to 3 are style examples"
  end

  test "with style examples, a crowded scene keeps one slot for them" do
    story = stories(:one)
    story.story_type.update!(style_reference_ids: %w[style-a style-b])
    %w[Andrew Thomas Philip Matthew].each do |name|
      @project.cast_members.create!(style: "anime", name: name, look: name, portrait_image_id: "img-#{name.downcase}", portrait_url: "https://x/#{name}.jpg")
    end
    _, references = LeonardoClient.send(:with_cast_references, "Peter, Jesus, Andrew, Thomas, Philip and Matthew eat.", story, LeonardoClient::NANO_BANANA_2_MODEL)

    assert_equal 6, references.size
    assert_equal [ "style-a" ], references.select { |r| r.dig("image", "type") == "UPLOADED" }.map { |r| r.dig("image", "id") }
  end

  test "a cast with style examples draws its portrait with them and without the anime wording" do
    @type.update!(style_reference_ids: %w[style-a], visual_style: "Style: hand-inked graphic novel illustration.")
    prompt = LeonardoClient.cast_portrait_prompt(@peter)

    assert_includes prompt, "Reference image 1 is a style example"
    assert_includes prompt, "hand-inked graphic novel illustration"
    assert_not_includes prompt, "anime"
  end

  test "a scene with no cast member sends no references" do
    story = stories(:one)
    prompt, references = LeonardoClient.send(:with_cast_references, "A quiet sea at dawn.", story, LeonardoClient::NANO_BANANA_2_MODEL)
    payload = LeonardoClient.send(:image_generation_payload, LeonardoClient::NANO_BANANA_2_MODEL, prompt, story.story_type, references: references)

    assert_nil payload.dig("parameters", "guidances")
  end

  test "scene prompts call shared characters by name instead of describing them" do
    story = stories(:one)
    story.update_columns(characters: [ @peter.to_character, { "name" => "the boatman", "physical_description" => "a young man in rust" } ])
    block = ChatGPTClient.send(:character_reference_block, story)

    assert_includes block, "- the boatman: a young man in rust"
    assert_includes block, "Characters with a fixed design (their reference portrait is added to every image automatically): Peter."
    assert_not_includes block, "curly silver-white hair"
  end

  test "a finished portrait is stored, and a stale generation is ignored" do
    @peter.update_columns(portrait_gen_id: "gen-new", portrait_image_id: nil, portrait_url: nil)
    done = { "generations_by_pk" => { "status" => "COMPLETE", "generated_images" => [ { "id" => "img-9", "url" => "https://cdn.leonardo.ai/p.jpg" } ] } }

    LeonardoClient.stub(:check_asset_generation_status, done) do
      LeonardoClient.check_cast_portrait(@peter, "gen-old")
      assert_nil @peter.reload.portrait_url
      LeonardoClient.check_cast_portrait(@peter, "gen-new")
    end

    @peter.reload
    assert_equal [ "img-9", "https://cdn.leonardo.ai/p.jpg", nil ], [ @peter.portrait_image_id, @peter.portrait_url, @peter.portrait_gen_id ]
  end
end
