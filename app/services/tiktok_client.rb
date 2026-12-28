require "httparty"
require "digest"

# TikTok Login (Desktop, with PKCE) and the Content Posting API.
#
# Setup (developers.tiktok.com): an app with Login Kit set up for Desktop,
# the Content Posting API product, the scopes in SCOPES, and
# http://localhost:3000/auth/tiktok/callback as a redirect URI. TikTok only
# allows http://localhost redirects for Desktop apps; web apps need https.
# TIKTOK_CLIENT_KEY and TIKTOK_CLIENT_SECRET go in .env.
#
# Until TikTok audits the app, direct posts are only visible to the account
# owner. Inbox drafts are finished in the TikTok app.
class TiktokClient
  class Error < StandardError; end
  class NotConfigured < Error; end

  API = "https://open.tiktokapis.com/v2".freeze
  SCOPES = %w[user.info.basic video.upload video.publish].freeze

  # TikTok wants chunks of 5–64 MB (the last may be bigger, up to 128 MB);
  # anything under 5 MB goes up whole.
  CHUNK_SIZE = 10 * 1024 * 1024
  MIN_CHUNK = 5 * 1024 * 1024

  def self.configured?
    ENV["TIKTOK_CLIENT_KEY"].present? && ENV["TIKTOK_CLIENT_SECRET"].present?
  end

  def self.redirect_uri
    ENV.fetch("TIKTOK_REDIRECT_URI", "http://localhost:3000/auth/tiktok/callback")
  end

  # ---- Login --------------------------------------------------------------

  # TikTok's PKCE challenge is the SHA-256 of the verifier in hex.
  def self.code_challenge(verifier)
    Digest::SHA256.hexdigest(verifier)
  end

  def self.authorize_url(state:, code_verifier:)
    raise NotConfigured, "Set TIKTOK_CLIENT_KEY and TIKTOK_CLIENT_SECRET in .env first." unless configured?

    query = {
      client_key: ENV["TIKTOK_CLIENT_KEY"],
      response_type: "code",
      scope: SCOPES.join(","),
      redirect_uri: redirect_uri,
      state: state,
      code_challenge: code_challenge(code_verifier),
      code_challenge_method: "S256"
    }
    "https://www.tiktok.com/v2/auth/authorize/?#{query.to_query}"
  end

  def self.exchange_code(code, code_verifier:)
    token_request(grant_type: "authorization_code", code: code, redirect_uri: redirect_uri, code_verifier: code_verifier)
  end

  # Returns new tokens, including a new refresh token that replaces the old one.
  def self.refresh(refresh_token)
    raise Error, "TikTok: this account has no refresh token. Connect it again." if refresh_token.blank?

    token_request(grant_type: "refresh_token", refresh_token: refresh_token)
  end

  # SocialAccount attributes for a token response.
  def self.token_attributes(tokens)
    now = Time.current
    {
      access_token: tokens.fetch("access_token"),
      token_expires_at: now + tokens["expires_in"].to_i.seconds,
      refresh_token: tokens["refresh_token"],
      refresh_token_expires_at: tokens["refresh_expires_in"].present? ? now + tokens["refresh_expires_in"].to_i.seconds : nil
    }
  end

  # ---- Account ------------------------------------------------------------

  # The creator's name, who they can post to, and their longest allowed video.
  def self.creator_info(token)
    data = api_post("post/publish/creator_info/query/", token, {})
    {
      username: data["creator_username"].to_s,
      nickname: data["creator_nickname"].to_s,
      privacy_options: Array(data["privacy_level_options"]).map(&:to_s),
      max_duration: data["max_video_post_duration_sec"]&.to_i
    }
  end

  # ---- Posting ------------------------------------------------------------

  # Starts a post and uploads the file. Returns the publish_id to check on.
  #   mode: "inbox"  → a draft in the creator's TikTok inbox
  #         "direct" → posted with the given privacy level and caption
  # cover_ms: the moment of the video TikTok shows as the cover (direct posts;
  # an inbox draft's cover is picked in the TikTok app).
  def self.upload_video(token:, path:, mode:, caption: nil, privacy_level: nil, cover_ms: nil)
    size = File.size(path)
    chunk_size, chunks = chunking(size)
    source = { source: "FILE_UPLOAD", video_size: size, chunk_size: chunk_size, total_chunk_count: chunks }

    data =
      if mode == "direct"
        raise Error, "Pick who can see this TikTok post." if privacy_level.blank?

        post_info = { title: caption.to_s.truncate(2200, omission: ""), privacy_level: privacy_level }
        post_info[:video_cover_timestamp_ms] = cover_ms.to_i if cover_ms.present?
        api_post("post/publish/video/init/", token, {
          post_info: post_info,
          source_info: source
        })
      else
        api_post("post/publish/inbox/video/init/", token, { source_info: source })
      end

    upload_chunks(data.fetch("upload_url"), path, size, chunk_size, chunks)
    data.fetch("publish_id").to_s
  end

  # status: PROCESSING_UPLOAD, PROCESSING_DOWNLOAD, SEND_TO_USER_INBOX,
  # PUBLISH_COMPLETE or FAILED (with fail_reason).
  def self.publish_status(token:, publish_id:)
    data = api_post("post/publish/status/fetch/", token, { publish_id: publish_id })
    {
      status: data["status"].to_s,
      fail_reason: data["fail_reason"].to_s,
      post_ids: Array(data["publicaly_available_post_id"]).map(&:to_s)
    }
  end

  # [chunk_size, total_chunk_count] for a file of this many bytes.
  def self.chunking(size)
    return [ size, 1 ] if size < MIN_CHUNK + CHUNK_SIZE

    [ CHUNK_SIZE, size / CHUNK_SIZE ]
  end

  # ---- HTTP ---------------------------------------------------------------

  def self.upload_chunks(upload_url, path, size, chunk_size, chunks)
    File.open(path, "rb") do |file|
      chunks.times do |index|
        first = index * chunk_size
        last = index == chunks - 1 ? size - 1 : first + chunk_size - 1
        body = file.read(last - first + 1)
        response = HTTParty.put(upload_url, body: body, timeout: 300, headers: {
          "Content-Type" => "video/mp4",
          "Content-Length" => body.bytesize.to_s,
          "Content-Range" => "bytes #{first}-#{last}/#{size}"
        })
        raise Error, "TikTok: upload failed (HTTP #{response.code})." unless response.code.to_i.in?([ 200, 201, 206 ])
      end
    end
  end

  def self.token_request(params)
    response = HTTParty.post("#{API}/oauth/token/", timeout: 60,
      headers: { "Content-Type" => "application/x-www-form-urlencoded" },
      body: params.merge(client_key: ENV["TIKTOK_CLIENT_KEY"], client_secret: ENV["TIKTOK_CLIENT_SECRET"]))
    body = response.parsed_response.is_a?(Hash) ? response.parsed_response : {}
    if !response.success? || body["error"].is_a?(String) || body["access_token"].blank?
      message = body["error_description"].presence || body["error"].presence || "HTTP #{response.code}"
      raise Error, "TikTok: #{message}"
    end
    body
  end

  def self.api_post(path, token, payload)
    response = HTTParty.post("#{API}/#{path}", timeout: 60, body: payload.to_json,
      headers: { "Authorization" => "Bearer #{token}", "Content-Type" => "application/json; charset=UTF-8" })
    body = response.parsed_response.is_a?(Hash) ? response.parsed_response : {}
    error = body["error"].is_a?(Hash) ? body["error"] : {}
    if !response.success? || (error["code"].present? && error["code"] != "ok")
      message = error["message"].presence || error["code"].presence || "HTTP #{response.code}"
      raise Error, "TikTok: #{message}"
    end
    body["data"] || {}
  end
  private_class_method :upload_chunks, :token_request, :api_post
end
