require "test_helper"
require "minitest/mock"

class SourcesControllerTest < ActionDispatch::IntegrationTest
  test "generate returns chatgpt text" do
    ChatGPTClient.stub(:generate_source_text, "drafted source") do
      post generate_source_url, params: { prompt: "write a source" }, as: :json
    end

    assert_response :success
    assert_equal "drafted source", JSON.parse(response.body)["text"]
  end

  test "generate rejects a blank prompt" do
    post generate_source_url, params: { prompt: "  " }, as: :json

    assert_response :unprocessable_entity
    assert_equal "Type something before sending it to ChatGPT.", JSON.parse(response.body)["error"]
  end

  test "create saves a source" do
    assert_difference("Source.count", 1) do
      post sources_url, params: { text: "saved source text" }, as: :json
    end

    source = Source.order(:id).last
    assert_response :success
    assert_equal "saved source text", source.text
  end

  test "verse_of_the_day returns the Serenity verse with a ready source text" do
    verse = SerenityClient::Verse.new(reference: "Salmos 23:1", text: "Jehová es mi pastor", explanation: "David confía.",
                                      translation: "RVR1909", locale: "es", shown_on: "2026-12-07")
    seen_locale = nil
    fake = ->(locale:) { seen_locale = locale; verse }
    SerenityClient.stub(:verse_of_the_day, fake) do
      get verse_of_the_day_source_url(locale: "es"), as: :json
    end

    assert_response :success
    body = JSON.parse(response.body)
    assert_equal "es", seen_locale
    assert_equal "David confía.", body["explanation"]
    assert_equal "Salmos 23:1\n\nJehová es mi pastor\n\nDavid confía.", body["text_for_source"]
  end

  test "verse_of_the_day reports a Serenity failure" do
    failing = ->(locale:) { raise SerenityClient::Error, "Serenity is down" }
    SerenityClient.stub(:verse_of_the_day, failing) do
      get verse_of_the_day_source_url, as: :json
    end

    assert_response :bad_gateway
    assert_equal "Serenity is down", JSON.parse(response.body)["error"]
  end
end
