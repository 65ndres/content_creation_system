# An account a project posts to.
#
#   instagram / facebook  linked through Facebook Login (MetaOauthController);
#                         the token is a Page access token, which publishes to
#                         the Page and the Instagram account connected to it
#   tiktok                linked through TikTok Login (TiktokOauthController);
#                         access tokens last hours, so the refresh token is
#                         kept too and replaced on every refresh

class SocialAccount < ApplicationRecord
  PLATFORMS = %w[instagram facebook tiktok].freeze
  PLATFORM_LABELS = { "instagram" => "Instagram", "facebook" => "Facebook", "tiktok" => "TikTok" }.freeze
  # inbox: a draft lands in the TikTok app to finish there. direct: posted
  # straight away (private until TikTok audits the app).
  POST_MODES = %w[inbox direct].freeze
  PRIVACY_LABELS = {
    "PUBLIC_TO_EVERYONE" => "Everyone",
    "MUTUAL_FOLLOW_FRIENDS" => "Friends",
    "FOLLOWER_OF_CREATOR" => "Followers",
    "SELF_ONLY" => "Only me"
  }.freeze

  belongs_to :project
  has_many :post_targets, dependent: :destroy
  has_many :social_stories, dependent: :destroy

  encrypts :access_token
  encrypts :refresh_token

  validates :platform, inclusion: { in: PLATFORMS }
  validates :external_id, :name, presence: true
  validates :external_id, uniqueness: { scope: [ :project_id, :platform ] }
  validates :post_mode, inclusion: { in: POST_MODES }

  scope :ordered, -> { order(:platform, :name) }

  def platform_label
    PLATFORM_LABELS.fetch(platform, platform.to_s.titleize)
  end

  def handle
    platform.in?(%w[instagram tiktok]) && username.present? ? "@#{username}" : name
  end

  def instagram?
    platform == "instagram"
  end

  def facebook?
    platform == "facebook"
  end

  def tiktok?
    platform == "tiktok"
  end

  # A TikTok direct post needs a privacy level chosen for each post.
  def needs_privacy_choice?
    tiktok? && post_mode == "direct"
  end

  def privacy_choices
    Array(privacy_options).presence || PRIVACY_LABELS.keys
  end

  # A TikTok access token that is valid for at least another five minutes,
  # refreshed (and the refresh token rotated) when it isn't.
  def fresh_access_token!
    return access_token unless tiktok?
    return access_token if token_expires_at.present? && token_expires_at > 5.minutes.from_now

    tokens = TiktokClient.refresh(refresh_token)
    update!(TiktokClient.token_attributes(tokens))
    access_token
  end
end
