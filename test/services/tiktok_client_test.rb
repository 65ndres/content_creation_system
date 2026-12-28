require "test_helper"
require "minitest/mock"

class TiktokClientTest < ActiveSupport::TestCase
  Response = Struct.new(:parsed_response, :code) do
    def success? = code.to_i.between?(200, 299)
  end

  setup do
    @saved = ENV.to_h.slice("TIKTOK_CLIENT_KEY", "TIKTOK_CLIENT_SECRET")
    ENV["TIKTOK_CLIENT_KEY"] = "ck"
    ENV["TIKTOK_CLIENT_SECRET"] = "cs"
  end

  teardown { %w[TIKTOK_CLIENT_KEY TIKTOK_CLIENT_SECRET].each { |k| ENV[k] = @saved[k] } }

  test "the login URL uses the desktop localhost redirect and a hex SHA-256 PKCE challenge" do
    url = URI(TiktokClient.authorize_url(state: "s1", code_verifier: "verifier-123"))
    query = Rack::Utils.parse_query(url.query)

    assert_equal "www.tiktok.com", url.host
    assert_equal "ck", query["client_key"]
    assert_equal "http://localhost:3000/auth/tiktok/callback", query["redirect_uri"]
    assert_equal Digest::SHA256.hexdigest("verifier-123"), query["code_challenge"]
    assert_equal "S256", query["code_challenge_method"]
    assert_equal %w[user.info.basic video.upload video.publish], query["scope"].split(",")
  end

  test "the login URL needs the app keys" do
    ENV["TIKTOK_CLIENT_KEY"] = nil
    assert_raises(TiktokClient::NotConfigured) { TiktokClient.authorize_url(state: "s", code_verifier: "v") }
  end

  test "chunking follows TikTok's 5 to 64 MB rule" do
    mb = 1024 * 1024
    assert_equal [ 3 * mb, 1 ], TiktokClient.chunking(3 * mb)
    assert_equal [ 14 * mb, 1 ], TiktokClient.chunking(14 * mb)
    assert_equal [ 10 * mb, 4 ], TiktokClient.chunking(47 * mb)
  end

  test "token attributes keep the rotated refresh token and expiry times" do
    freeze_time do
      attrs = TiktokClient.token_attributes("access_token" => "a", "expires_in" => 86_400,
                                            "refresh_token" => "r2", "refresh_expires_in" => 31_536_000)
      assert_equal "r2", attrs[:refresh_token]
      assert_equal 1.day.from_now, attrs[:token_expires_at]
      assert_equal 365.days.from_now, attrs[:refresh_token_expires_at]
    end
  end

  test "an inbox upload starts a draft and PUTs the file in order" do
    file = Tempfile.new([ "v", ".mp4" ])
    file.binmode
    file.write("x" * (16 * 1024 * 1024))
    file.flush
    posts = []
    puts_seen = []
    post_stub = ->(url, **opts) { posts << [ url, JSON.parse(opts[:body]) ]; Response.new({ "data" => { "publish_id" => "p-1", "upload_url" => "https://up.tiktok/x" }, "error" => { "code" => "ok" } }, 200) }
    put_stub = ->(url, **opts) { puts_seen << opts[:headers]["Content-Range"]; Response.new({}, 201) }

    HTTParty.stub(:post, post_stub) do
      HTTParty.stub(:put, put_stub) do
        assert_equal "p-1", TiktokClient.upload_video(token: "t", path: file.path, mode: "inbox")
      end
    end

    url, body = posts.first
    assert_match "/post/publish/inbox/video/init/", url
    assert_equal({ "source" => "FILE_UPLOAD", "video_size" => 16_777_216, "chunk_size" => 10_485_760, "total_chunk_count" => 1 }, body["source_info"])
    assert_equal [ "bytes 0-16777215/16777216" ], puts_seen
  ensure
    file&.close!
  end

  test "a direct post sends the caption and chosen privacy, and needs a privacy level" do
    file = Tempfile.new([ "v", ".mp4" ])
    file.write("small")
    file.flush
    sent = nil
    post_stub = ->(url, **opts) { sent = [ url, JSON.parse(opts[:body]) ]; Response.new({ "data" => { "publish_id" => "p-2", "upload_url" => "https://up" }, "error" => { "code" => "ok" } }, 200) }

    HTTParty.stub(:post, post_stub) do
      HTTParty.stub(:put, ->(*, **) { Response.new({}, 201) }) do
        TiktokClient.upload_video(token: "t", path: file.path, mode: "direct", caption: "Hi #faith", privacy_level: "SELF_ONLY")
      end
    end
    assert_match "/post/publish/video/init/", sent[0]
    assert_equal({ "title" => "Hi #faith", "privacy_level" => "SELF_ONLY" }, sent[1]["post_info"])

    HTTParty.stub(:post, post_stub) do
      HTTParty.stub(:put, ->(*, **) { Response.new({}, 201) }) do
        TiktokClient.upload_video(token: "t", path: file.path, mode: "direct", caption: "Hi", privacy_level: "SELF_ONLY", cover_ms: 8_500)
      end
    end
    assert_equal 8_500, sent[1]["post_info"]["video_cover_timestamp_ms"]

    assert_raises(TiktokClient::Error) { TiktokClient.upload_video(token: "t", path: file.path, mode: "direct") }
  ensure
    file&.close!
  end

  test "TikTok API errors come through" do
    error = Response.new({ "error" => { "code" => "access_token_invalid", "message" => "The access token is invalid." } }, 401)

    HTTParty.stub(:post, error) do
      raised = assert_raises(TiktokClient::Error) { TiktokClient.creator_info("bad") }
      assert_equal "TikTok: The access token is invalid.", raised.message
    end
  end
end
