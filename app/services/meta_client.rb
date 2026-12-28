require "httparty"

# Facebook Login and the Graph API calls for publishing to Facebook Pages and
# the Instagram accounts connected to them.
#
# Setup (developers.facebook.com): a Meta app with Facebook Login, the
# permissions in SCOPES, and http://localhost:3000/auth/meta/callback as a
# valid OAuth redirect URI. META_APP_ID and META_APP_SECRET go in .env.
#
# Business apps use Facebook Login for Business, where the permissions live in
# a "configuration" instead: set META_CONFIG_ID to its ID and the login asks
# for that configuration rather than SCOPES.
class MetaClient
  class Error < StandardError; end
  class NotConfigured < Error; end

  SCOPES = %w[
    pages_show_list
    pages_read_engagement
    pages_manage_posts
    business_management
    instagram_basic
    instagram_content_publish
  ].freeze

  # Facebook Reels accepts 3–90 seconds; longer videos go up as Page videos.
  FACEBOOK_REEL_MAX_SECONDS = 90

  def self.version
    ENV.fetch("META_GRAPH_VERSION", "v26.0")
  end

  def self.graph_url(path)
    "https://graph.facebook.com/#{version}/#{path.delete_prefix('/')}"
  end

  def self.configured?
    ENV["META_APP_ID"].present? && ENV["META_APP_SECRET"].present?
  end

  def self.redirect_uri
    ENV.fetch("META_REDIRECT_URI", "http://localhost:3000/auth/meta/callback")
  end

  # ---- Facebook Login --------------------------------------------------------

  def self.authorize_url(state:)
    raise NotConfigured, "Set META_APP_ID and META_APP_SECRET in .env first." unless configured?

    query = { client_id: ENV["META_APP_ID"], redirect_uri: redirect_uri, state: state, response_type: "code" }
    if ENV["META_CONFIG_ID"].present?
      query[:config_id] = ENV["META_CONFIG_ID"]
    else
      query[:scope] = SCOPES.join(",")
    end
    "https://www.facebook.com/#{version}/dialog/oauth?#{query.to_query}"
  end

  # Code → short-lived user token → long-lived user token (about 60 days).
  # Page tokens fetched with a long-lived user token don't expire.
  def self.exchange_code(code)
    short = get("oauth/access_token", client_id: ENV["META_APP_ID"], client_secret: ENV["META_APP_SECRET"],
                                      redirect_uri: redirect_uri, code: code)
    long = get("oauth/access_token", grant_type: "fb_exchange_token", client_id: ENV["META_APP_ID"],
                                     client_secret: ENV["META_APP_SECRET"], fb_exchange_token: short.fetch("access_token"))
    long.fetch("access_token")
  end

  # Pages the person manages, each with its token and connected Instagram account.
  def self.pages(user_token)
    data = get("me/accounts", access_token: user_token, limit: 100,
                              fields: "id,name,access_token,instagram_business_account{id,username,name}")
    Array(data["data"]).map do |page|
      ig = page["instagram_business_account"]
      {
        id: page["id"].to_s,
        name: page["name"].to_s,
        access_token: page["access_token"].to_s,
        instagram: ig && { id: ig["id"].to_s, username: ig["username"].to_s, name: ig["name"].presence || ig["username"].to_s }
      }
    end
  end

  # ---- Instagram Reels ------------------------------------------------------

  # cover_url: a public JPEG Instagram fetches as the Reels cover.
  def self.create_instagram_reel(ig_user_id:, token:, video_url:, caption:, cover_url: nil)
    params = { access_token: token, media_type: "REELS", video_url: video_url, caption: caption, share_to_feed: true }
    params[:cover_url] = cover_url if cover_url.present?
    post("#{ig_user_id}/media", params).fetch("id").to_s
  end

  # A story container (no caption); published like a reel once FINISHED.
  def self.create_instagram_story(ig_user_id:, token:, video_url:)
    post("#{ig_user_id}/media", access_token: token, media_type: "STORIES", video_url: video_url).fetch("id").to_s
  end

  # status_code: IN_PROGRESS, FINISHED, ERROR, EXPIRED or PUBLISHED.
  def self.instagram_container_status(container_id:, token:)
    data = get(container_id, access_token: token, fields: "status_code,status")
    { code: data["status_code"].to_s, detail: data["status"].to_s }
  end

  def self.publish_instagram_container(ig_user_id:, container_id:, token:)
    post("#{ig_user_id}/media_publish", access_token: token, creation_id: container_id).fetch("id").to_s
  end

  def self.instagram_permalink(media_id:, token:)
    get(media_id, access_token: token, fields: "permalink")["permalink"]
  end

  # ---- Facebook Page video --------------------------------------------------

  # Reels for videos up to 90 seconds; a regular Page video for longer ones.
  # cover_url: a public image set as the video's thumbnail (see set_facebook_thumbnail).
  def self.publish_facebook_video(page_id:, token:, video_url:, description:, duration:, cover_url: nil)
    if duration.present? && duration <= FACEBOOK_REEL_MAX_SECONDS
      publish_facebook_reel(page_id: page_id, token: token, video_url: video_url, description: description, cover_url: cover_url)
    else
      publish_facebook_page_video(page_id: page_id, token: token, video_url: video_url, description: description, cover_url: cover_url)
    end
  end

  def self.publish_facebook_reel(page_id:, token:, video_url:, description:, cover_url: nil)
    video_id = upload_facebook_reel(page_id: page_id, token: token, video_url: video_url)
    set_facebook_thumbnail(video_id: video_id, token: token, image_url: cover_url)
    post("#{page_id}/video_reels", access_token: token, video_id: video_id, upload_phase: "finish",
                                   video_state: "PUBLISHED", description: description)
    { id: video_id, permalink: "https://www.facebook.com/reel/#{video_id}" }
  end

  # Facebook keeps scheduled posts itself and publishes them on time, so they
  # show in Meta Business Suite and don't need the studio running.
  FACEBOOK_SCHEDULE_MIN_LEAD = 10.minutes
  FACEBOOK_SCHEDULE_MAX_LEAD = 29.days # Reels; Page videos allow 6 months

  # Upload the video now for Facebook to publish at `at`. Returns its video id.
  def self.schedule_facebook_video(page_id:, token:, video_url:, description:, duration:, at:, cover_url: nil)
    if duration.present? && duration <= FACEBOOK_REEL_MAX_SECONDS
      video_id = upload_facebook_reel(page_id: page_id, token: token, video_url: video_url)
      set_facebook_thumbnail(video_id: video_id, token: token, image_url: cover_url)
      post("#{page_id}/video_reels", access_token: token, video_id: video_id, upload_phase: "finish",
                                     video_state: "SCHEDULED", scheduled_publish_time: at.to_i, description: description)
      video_id
    else
      video_id = post("#{page_id}/videos", access_token: token, file_url: video_url, description: description,
                                           published: false, scheduled_publish_time: at.to_i).fetch("id").to_s
      set_facebook_thumbnail(video_id: video_id, token: token, image_url: cover_url)
      video_id
    end
  end

  # Upload the cover image as the video's preferred thumbnail. Facebook takes
  # the image file itself, so it is downloaded first. A cover that can't be set
  # never stops the post: Facebook then picks a frame. Returns true when set.
  def self.set_facebook_thumbnail(video_id:, token:, image_url:)
    return false if image_url.blank?

    image = HTTParty.get(image_url, timeout: 60)
    raise Error, "cover image HTTP #{image.code}" unless image.success?

    Tempfile.create([ "cover-#{video_id}", ".jpg" ], binmode: true) do |file|
      file.write(image.body)
      file.flush
      file.rewind
      parse!(HTTParty.post(graph_url("#{video_id}/thumbnails"),
                           body: { access_token: token, is_preferred: true, source: file }, multipart: true, timeout: 120))
    end
    true
  rescue StandardError => e
    Rails.logger.warn("MetaClient cover for video #{video_id} not set: #{e.message}")
    false
  end

  # Whether a scheduled video has gone live, and its link once it has.
  def self.facebook_video_status(video_id:, token:)
    body = get(video_id, access_token: token, fields: "published,permalink_url")
    permalink = body["permalink_url"].presence
    permalink = "https://www.facebook.com#{permalink}" if permalink&.start_with?("/")
    { published: body["published"] == true, permalink: permalink }
  end

  # Take a scheduled video off Facebook (moved, edited or unscheduled).
  def self.delete_facebook_video(video_id:, token:)
    parse!(HTTParty.delete(graph_url(video_id), query: { access_token: token }, timeout: 60))
    true
  end

  # ---- Facebook Page story ---------------------------------------------------

  # Start an upload session, let Facebook fetch the video, then publish it.
  # Facebook can't schedule stories, so this posts it now.
  def self.publish_facebook_video_story(page_id:, token:, video_url:)
    video_id = post("#{page_id}/video_stories", access_token: token, upload_phase: "start").fetch("video_id").to_s
    rupload(video_id: video_id, token: token, video_url: video_url)
    body = post("#{page_id}/video_stories", access_token: token, upload_phase: "finish", video_id: video_id)
    post_id = body["post_id"].presence&.to_s || video_id
    { id: post_id, permalink: "https://www.facebook.com/stories/#{page_id}" }
  end

  def self.upload_facebook_reel(page_id:, token:, video_url:)
    video_id = post("#{page_id}/video_reels", access_token: token, upload_phase: "start").fetch("video_id").to_s
    rupload(video_id: video_id, token: token, video_url: video_url)
    video_id
  end
  private_class_method :upload_facebook_reel

  # Facebook downloads the video from video_url into the upload session.
  def self.rupload(video_id:, token:, video_url:)
    upload = HTTParty.post("https://rupload.facebook.com/video-upload/#{version}/#{video_id}",
                           headers: { "Authorization" => "OAuth #{token}", "file_url" => video_url },
                           timeout: 120)
    parse!(upload)
  end
  private_class_method :rupload

  def self.publish_facebook_page_video(page_id:, token:, video_url:, description:, cover_url: nil)
    video_id = post("#{page_id}/videos", access_token: token, file_url: video_url, description: description).fetch("id").to_s
    set_facebook_thumbnail(video_id: video_id, token: token, image_url: cover_url)
    permalink = get(video_id, access_token: token, fields: "permalink_url")["permalink_url"].presence
    permalink = "https://www.facebook.com#{permalink}" if permalink&.start_with?("/")
    { id: video_id, permalink: permalink }
  rescue Error => e
    raise e unless video_id
    { id: video_id, permalink: nil }
  end

  # ---- HTTP -----------------------------------------------------------------

  def self.get(path, params)
    parse!(HTTParty.get(graph_url(path), query: params, timeout: 60))
  end

  def self.post(path, params)
    parse!(HTTParty.post(graph_url(path), body: params, timeout: 120))
  end

  def self.parse!(response)
    body = response.parsed_response
    body = JSON.parse(body) if body.is_a?(String) && body.start_with?("{")
    body = {} unless body.is_a?(Hash)

    if !response.success? || body["error"].present?
      error = body["error"].is_a?(Hash) ? body["error"] : {}
      message = error["error_user_msg"].presence || error["message"].presence || "HTTP #{response.code}"
      raise Error, "Meta: #{message}"
    end
    body
  end
  private_class_method :get, :post, :parse!
end
