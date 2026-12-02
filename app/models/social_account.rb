# An Instagram account or Facebook Page a project posts to. Linked through
# Facebook Login (MetaOauthController); the token is a Page access token, which
# publishes to the Page and to the Instagram account connected to it.
class SocialAccount < ApplicationRecord
  PLATFORMS = %w[instagram facebook].freeze
  PLATFORM_LABELS = { "instagram" => "Instagram", "facebook" => "Facebook" }.freeze

  belongs_to :project
  has_many :post_targets, dependent: :destroy

  encrypts :access_token

  validates :platform, inclusion: { in: PLATFORMS }
  validates :external_id, :name, presence: true
  validates :external_id, uniqueness: { scope: [ :project_id, :platform ] }

  scope :ordered, -> { order(:platform, :name) }

  def platform_label
    PLATFORM_LABELS.fetch(platform, platform.to_s.titleize)
  end

  def handle
    platform == "instagram" && username.present? ? "@#{username}" : name
  end

  def instagram?
    platform == "instagram"
  end

  def facebook?
    platform == "facebook"
  end
end
