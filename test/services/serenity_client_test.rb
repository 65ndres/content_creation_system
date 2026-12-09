require "test_helper"
require "minitest/mock"

class SerenityClientTest < ActiveSupport::TestCase
  FakeResponse = Struct.new(:code, :parsed_response, :body) do
    def success? = code.between?(200, 299)
  end

  test "verse_of_the_day asks for the locale and studio date and returns the verse" do
    payload = { "verse" => { "reference" => "Efesios 1:11-12", "text" => "En él…", "explanation" => "Pablo escribe…",
                             "translation" => "RVR1909", "locale" => "es" }, "shown_on" => "2026-12-07" }
    seen = nil
    fake_get = lambda do |url, **options|
      seen = [ url, options[:query] ]
      FakeResponse.new(200, payload, payload.to_json)
    end

    verse = HTTParty.stub(:get, fake_get) { SerenityClient.verse_of_the_day(locale: "es", time_zone: "America/New_York") }

    assert_equal "#{SerenityClient.base_url}/verses/his_will_guest", seen[0]
    assert_equal({ locale: "es", time_zone: "America/New_York" }, seen[1])
    assert_equal "Efesios 1:11-12", verse.reference
    assert_equal "Pablo escribe…", verse.explanation
    assert_equal "2026-12-07", verse.shown_on
    assert_equal "Efesios 1:11-12\n\nEn él…\n\nPablo escribe…", verse.to_source_text
  end

  test "verse_of_the_day asks for a given date" do
    payload = { "verse" => { "reference" => "Psalm 23:1", "text" => "The Lord is my shepherd", "explanation" => "David…",
                             "locale" => "en" }, "shown_on" => "2026-12-10" }
    seen = nil
    fake_get = lambda do |_url, **options|
      seen = options[:query]
      FakeResponse.new(200, payload, payload.to_json)
    end

    verse = HTTParty.stub(:get, fake_get) { SerenityClient.verse_of_the_day(locale: "en", date: Date.new(2026, 12, 10)) }

    assert_equal "2026-12-10", seen[:date]
    assert_equal "Psalm 23:1", verse.reference
  end

  test "verse_of_the_day raises when the API answers for another day" do
    payload = { "verse" => { "reference" => "Psalm 23:1", "text" => "The Lord is my shepherd" }, "shown_on" => "2026-12-08" }
    fake_get = ->(*, **) { FakeResponse.new(200, payload, payload.to_json) }

    error = assert_raises(SerenityClient::Error) do
      HTTParty.stub(:get, fake_get) { SerenityClient.verse_of_the_day(date: Date.new(2026, 12, 10)) }
    end
    assert_match "2026-12-08", error.message
  end

  test "verse_of_the_day raises when Serenity answers with an error" do
    fake_get = ->(*, **) { FakeResponse.new(404, { "error" => "No verse" }, "{}") }

    error = assert_raises(SerenityClient::Error) do
      HTTParty.stub(:get, fake_get) { SerenityClient.verse_of_the_day }
    end
    assert_match "No verse", error.message
  end

  test "verse_of_the_day rejects an unknown locale" do
    assert_raises(ArgumentError) { SerenityClient.verse_of_the_day(locale: "fr") }
  end
end
