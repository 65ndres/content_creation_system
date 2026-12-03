require "test_helper"
require "minitest/mock"

class MetaClientTest < ActiveSupport::TestCase
  test "the login URL asks for the publishing permissions and returns to the callback" do
    with_env("META_APP_ID" => "123", "META_APP_SECRET" => "shh", "META_CONFIG_ID" => nil) do
      url = URI(MetaClient.authorize_url(state: "abc"))
      query = Rack::Utils.parse_query(url.query)

      assert_equal "www.facebook.com", url.host
      assert_equal "123", query["client_id"]
      assert_equal "abc", query["state"]
      assert_equal "http://localhost:3000/auth/meta/callback", query["redirect_uri"]
      assert_includes query["scope"].split(","), "instagram_content_publish"
    end
  end

  test "with a Facebook Login for Business configuration, the login asks for it instead of scopes" do
    with_env("META_APP_ID" => "123", "META_APP_SECRET" => "shh", "META_CONFIG_ID" => "987654") do
      query = Rack::Utils.parse_query(URI(MetaClient.authorize_url(state: "abc")).query)

      assert_equal "987654", query["config_id"]
      assert_nil query["scope"]
      assert_equal "code", query["response_type"]
    end
  end

  test "the login URL needs the app keys" do
    with_env("META_APP_ID" => nil, "META_APP_SECRET" => nil) do
      assert_raises(MetaClient::NotConfigured) { MetaClient.authorize_url(state: "abc") }
    end
  end

  test "facebook gets a reel up to 90 seconds and a page video when longer" do
    MetaClient.stub(:publish_facebook_reel, ->(**) { :reel }) do
      MetaClient.stub(:publish_facebook_page_video, ->(**) { :page_video }) do
        args = { page_id: "1", token: "t", video_url: "https://x/v.mp4", description: "d" }
        assert_equal :reel, MetaClient.publish_facebook_video(**args, duration: 59.5)
        assert_equal :page_video, MetaClient.publish_facebook_video(**args, duration: 103.0)
        assert_equal :page_video, MetaClient.publish_facebook_video(**args, duration: nil)
      end
    end
  end

  test "scheduling sends Facebook the time: a scheduled reel, or an unpublished page video" do
    posts = []
    fake_post = ->(path, params) { posts << [ path, params ]; { "video_id" => "r1", "id" => "v1" } }
    ok = Struct.new(:parsed_response, :code) { def success? = true }.new({ "success" => true }, 200)
    at = Time.zone.parse("2030-01-05 14:00 UTC")

    MetaClient.stub(:post, fake_post) do
      HTTParty.stub(:post, ok) do
        assert_equal "r1", MetaClient.schedule_facebook_video(page_id: "p", token: "t", video_url: "https://x/v.mp4",
                                                              description: "d", duration: 45.0, at: at)
      end
      assert_equal "v1", MetaClient.schedule_facebook_video(page_id: "p", token: "t", video_url: "https://x/v.mp4",
                                                            description: "d", duration: 120.0, at: at)
    end

    finish = posts.find { |_, params| params[:upload_phase] == "finish" }.last
    assert_equal "SCHEDULED", finish[:video_state]
    assert_equal at.to_i, finish[:scheduled_publish_time]
    page_video = posts.find { |path, _| path == "p/videos" }.last
    assert_equal false, page_video[:published]
    assert_equal at.to_i, page_video[:scheduled_publish_time]
  end

  test "Meta error messages come through" do
    response = Struct.new(:parsed_response, :code) do
      def success? = false
    end.new({ "error" => { "message" => "Invalid OAuth access token." } }, 400)

    HTTParty.stub(:get, response) do
      error = assert_raises(MetaClient::Error) { MetaClient.instagram_permalink(media_id: "1", token: "bad") }
      assert_equal "Meta: Invalid OAuth access token.", error.message
    end
  end

  private

  def with_env(values)
    saved = values.keys.to_h { |key| [ key, ENV[key] ] }
    values.each { |key, value| ENV[key] = value }
    yield
  ensure
    saved.each { |key, value| ENV[key] = value }
  end
end
