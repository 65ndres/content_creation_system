require "test_helper"
require "minitest/mock"

class ChatGPTClientTest < ActiveSupport::TestCase
  test "summarize narration returns a shorter rewrite" do
    ChatGPTClient.stub(:responses_request, "The island stayed quiet.") do
      assert_equal "The island stayed quiet.", ChatGPTClient.summarize_narration(
        "The island was quiet tonight under the stars and nobody spoke."
      )
    end
  end

  test "summarize narration rejects a rewrite that is not shorter" do
    ChatGPTClient.stub(:responses_request, "one two three four five") do
      assert_equal "", ChatGPTClient.summarize_narration("one two three four")
    end
  end

  test "character prompt carries the image rules and the names already designed" do
    story = stories(:one)
    story.story_type.update_columns(visual_style: "paper relief", scenes_json_prompts: "Do not depict God as a human figure.")
    story.update_columns(text: "Jesus spoke to John.")

    sent = nil
    ChatGPTClient.stub(:responses_request, ->(input) { sent = input; "{}" }) do
      ChatGPTClient.generate_story_characters(story, fixed_cast: [ { "name" => "Jesus", "physical_description" => "robe" } ])
    end

    assert_includes sent, "visual style: paper relief"
    assert_includes sent, "Image instructions:\nDo not depict God as a human figure."
    assert_includes sent, "already designed, so do not list them, and leave out anyone the image instructions say is drawn as one of them: Jesus."
    assert sent.end_with?("Story: Jesus spoke to John.")
  end

  test "post caption always asks for the teaching" do
    story = stories(:one)
    sent = nil
    ChatGPTClient.stub(:responses_request, ->(input) { sent = input; "A caption" }) do
      assert_equal "A caption", ChatGPTClient.generate_post_caption(story)
    end
    assert_includes sent, "✨ The teaching:"
    refute_includes sent, "Teaching (use word for word)"
  end

  test "post caption of a verse + teaching story carries Serenity's teaching word for word" do
    story = stories(:one)
    story.story_type.update!(render_settings: { "karaoke" => true, "verse_teaching" => true })
    story.source.update!(text: "John 3:16\n\nFor God so loved the world.\n\nJesus tells Nicodemus how much God loves people.")
    sent = nil
    ChatGPTClient.stub(:responses_request, ->(input) { sent = input; "A caption" }) do
      ChatGPTClient.generate_post_caption(story)
    end
    assert_includes sent, "Teaching (use word for word):\nJesus tells Nicodemus how much God loves people."
    assert sent.end_with?("Include this hashtag with the others on the last line: #John3")
  end

  test "bible chapter hashtag joins the book and chapter of the opening reference" do
    assert_equal "#Luke1", ChatGPTClient.bible_chapter_hashtag("Luke chapter 1, verses 39 to 45. Mary arose in those days.")
    assert_equal "#Isaiah9", ChatGPTClient.bible_chapter_hashtag("Isaiah 9:6\n\nFor a child is born to us.")
    assert_equal "#1Corinthians13", ChatGPTClient.bible_chapter_hashtag("1 Corinthians 13:4-7\n\nLove is patient.")
    assert_equal "#SongOfSongs2", ChatGPTClient.bible_chapter_hashtag("Song of Songs 2:4\n\nHis banner over me is love.")
    assert_equal "#Lucas2", ChatGPTClient.bible_chapter_hashtag("Lucas capítulo 2, versículos 1 al 14.")
    assert_nil ChatGPTClient.bible_chapter_hashtag("Almost every home has a nativity scene at Christmas.")
    assert_nil ChatGPTClient.bible_chapter_hashtag("Day 3 of Advent: 12 days to go.")
  end

  test "post caption of a passage asks for its book and chapter hashtag and adds it if left out" do
    story = stories(:one)
    story.source.update!(text: "Luke chapter 1, verses 39 to 45. Mary arose in those days.")
    sent = nil
    ChatGPTClient.stub(:responses_request, ->(input) { sent = input; "A caption\n\n#Gospel #Faith" }) do
      assert_equal "A caption\n\n#Gospel #Faith #Luke1", ChatGPTClient.generate_post_caption(story)
    end
    assert sent.end_with?("Include this hashtag with the others on the last line: #Luke1")

    ChatGPTClient.stub(:responses_request, "A caption\n\n#Luke145 #Gospel") do
      assert_equal "A caption\n\n#Luke145 #Gospel #Luke1", ChatGPTClient.generate_post_caption(story)
    end
    ChatGPTClient.stub(:responses_request, "A caption\n\n#Luke1 #Gospel") do
      assert_equal "A caption\n\n#Luke1 #Gospel", ChatGPTClient.generate_post_caption(story)
    end
  end

  test "an image review shows the model the image with the scene, prompt and character descriptions" do
    scene = scenes(:one)
    scene.story.update_columns(characters: [ { "name" => "Zacharias", "physical_description" => "Elderly man with a Soft White beard" } ])
    sent = nil
    answer = %(```json\n{"ok": false, "problems": ["Zacharias looks young."], "fixed_prompt": "Old Zacharias prays."}\n```)
    verdict = ChatGPTClient.stub(:responses_request, ->(input) { sent = input; answer }) do
      ChatGPTClient.review_scene_image(scene, image_url: "https://cdn.leonardo.ai/z.jpg", prompt: "Zacharias prays.")
    end

    assert_equal({ "ok" => false, "problems" => [ "Zacharias looks young." ], "notes" => [], "fixed_prompt" => "Old Zacharias prays." }, verdict)
    content = sent.first["content"]
    assert_equal({ "type" => "input_image", "image_url" => "https://cdn.leonardo.ai/z.jpg" }, content.last)
    assert_includes content.first["text"], "Zacharias: Elderly man with a Soft White beard"
    assert_includes content.first["text"], "Image prompt:\nZacharias prays."
  end

  test "an image review answer that is not a verdict raises" do
    ChatGPTClient.stub(:responses_request, "Looks great!") do
      assert_raises(JSON::ParserError) do
        ChatGPTClient.review_scene_image(scenes(:one), image_url: "https://cdn.leonardo.ai/z.jpg", prompt: "x")
      end
    end
  end
end
