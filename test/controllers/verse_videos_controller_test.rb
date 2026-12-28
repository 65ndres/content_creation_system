require "test_helper"
require "minitest/mock"

class VerseVideosControllerTest < ActionDispatch::IntegrationTest
  setup do
    @type = story_types(:two)
    @type.update!(render_settings: { "karaoke" => true, "verse_teaching" => true })
    @verse = SerenityClient::Verse.new(reference: "John 3:16", text: "For God so loved the world, that he gave his only Son.",
                                       explanation: "Jesus tells Nicodemus how much God loves people.", translation: "ESV",
                                       locale: "en", shown_on: "2026-12-10")
  end

  test "loads the verse planned for the picked date and language" do
    seen = nil
    fake = ->(locale:, date:) { seen = [ locale, date ]; @verse }
    SerenityClient.stub(:verse_of_the_day, fake) { get verse_video_url(date: "2026-12-10", locale: "en") }

    assert_response :success
    assert_equal [ "en", Date.new(2026, 12, 10) ], seen
    assert_includes response.body, "For God so loved the world"
    assert_includes response.body, "Teaching of the day"
    assert_includes response.body, "John chapter 3, verse 16."
  end

  test "create saves the source and queues a verse + teaching story" do
    SerenityClient.stub(:verse_of_the_day, ->(**) { @verse }) do
      assert_difference [ "Source.count", "Story.count" ], 1 do
        post create_verse_video_url, params: { date: "2026-12-10", locale: "en" }
      end
    end

    story = Story.order(:id).last
    assert_redirected_to story_url(story)
    assert_equal @type, story.story_type
    assert_equal @verse.to_source_text, story.source.text
    assert story.auto_produce?
  end

  test "verse videos use Lucid Origin even when the project defaults to Nano Banana 2" do
    @type.project.update!(default_image_generation_model: "nano-banana-2")
    SerenityClient.stub(:verse_of_the_day, ->(**) { @verse }) do
      post create_verse_video_url, params: { date: "2026-12-10", locale: "en" }
    end

    assert_equal "lucid", Story.order(:id).last.image_generation_model
  end

  test "a verse without a teaching can't become a video" do
    @verse.explanation = nil
    SerenityClient.stub(:verse_of_the_day, ->(**) { @verse }) do
      assert_no_difference "Story.count" do
        post create_verse_video_url, params: { date: "2026-12-10", locale: "en" }
      end
    end

    assert_response :unprocessable_entity
    assert_includes response.body, "has no teaching yet"
  end

  test "a day with nothing planned says so" do
    missing = ->(**) { raise SerenityClient::Error, "Serenity API verse of the day failed (404): No verse" }
    SerenityClient.stub(:verse_of_the_day, missing) { get verse_video_url(date: "2027-03-01", locale: "es") }

    assert_response :success
    assert_includes response.body, "Serenity has no verse planned for March 1, 2027."
  end

  test "the style picker queues the 10-second cards type" do
    cards = @type.dup.tap { |t| t.update!(name: "Verse cards", render_settings: { "karaoke" => true, "verse_teaching" => true, "cards" => true }) }
    SerenityClient.stub(:verse_of_the_day, ->(**) { @verse }) do
      get verse_video_url(date: "2026-12-10", locale: "en", style: "cards")
      assert_includes response.body, "two cards, 5 seconds each"
      post create_verse_video_url, params: { date: "2026-12-10", locale: "en", style: "cards" }
    end

    assert_equal cards, Story.order(:id).last.story_type
  end
end
