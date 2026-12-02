require "test_helper"
require "minitest/mock"

class TiktokOauthControllerTest < ActionDispatch::IntegrationTest
  TOKENS = { "access_token" => "tt-a", "expires_in" => 86_400, "refresh_token" => "tt-r", "refresh_expires_in" => 31_536_000,
             "open_id" => "open-77", "scope" => "user.info.basic,video.upload,video.publish" }.freeze
  INFO = { username: "promesas.app", nickname: "Promesas", privacy_options: %w[PUBLIC_TO_EVERYONE SELF_ONLY], max_duration: 600 }.freeze

  setup do
    @saved = ENV.to_h.slice("TIKTOK_CLIENT_KEY", "TIKTOK_CLIENT_SECRET")
    ENV["TIKTOK_CLIENT_KEY"] = "ck"
    ENV["TIKTOK_CLIENT_SECRET"] = "cs"
  end

  teardown { %w[TIKTOK_CLIENT_KEY TIKTOK_CLIENT_SECRET].each { |k| ENV[k] = @saved[k] } }

  test "settings offers Connect TikTok, off until the app keys are set" do
    get project_settings_url
    assert_select "form[action=?] button:not([disabled])", connect_tiktok_path, text: "Connect TikTok"

    ENV["TIKTOK_CLIENT_KEY"] = nil
    get project_settings_url
    assert_select "form[action=?] button[disabled]", connect_tiktok_path
  end

  test "connecting links the account with its tokens, name and privacy options" do
    post connect_tiktok_url
    location = URI(response.location)
    assert_equal "www.tiktok.com", location.host
    state = Rack::Utils.parse_query(location.query)["state"]

    exchange = ->(code, code_verifier:) do
      assert_equal "the-code", code
      assert_equal Rack::Utils.parse_query(location.query)["code_challenge"], Digest::SHA256.hexdigest(code_verifier)
      TOKENS
    end
    assert_difference -> { SocialAccount.where(platform: "tiktok").count }, 1 do
      TiktokClient.stub(:exchange_code, exchange) do
        TiktokClient.stub(:creator_info, INFO) do
          get tiktok_callback_url(project: nil), params: { code: "the-code", state: state }
        end
      end
    end

    assert_redirected_to project_settings_url
    account = projects(:promesas).social_accounts.find_by!(platform: "tiktok")
    assert_equal [ "open-77", "promesas.app", "inbox" ], [ account.external_id, account.username, account.post_mode ]
    assert_equal "tt-r", account.refresh_token
    assert_equal %w[PUBLIC_TO_EVERYONE SELF_ONLY], account.privacy_options
    follow_redirect!
    assert_select ".flash", "Linked TikTok @promesas.app."
  end

  test "a sign-in without upload permission links nothing" do
    post connect_tiktok_url
    state = Rack::Utils.parse_query(URI(response.location).query)["state"]

    assert_no_difference -> { SocialAccount.count } do
      TiktokClient.stub(:exchange_code, ->(*, **) { TOKENS.merge("scope" => "user.info.basic") }) do
        get tiktok_callback_url(project: nil), params: { code: "c", state: state }
      end
    end
    follow_redirect!
    assert_select ".flash-alert", /didn't grant permission/
  end

  test "a forged state links nothing" do
    post connect_tiktok_url

    get tiktok_callback_url(project: nil), params: { code: "c", state: "forged" }

    follow_redirect!
    assert_select ".flash-alert", /didn't match/
  end

  test "switching an account between inbox drafts and direct posts" do
    account = projects(:promesas).social_accounts.create!(platform: "tiktok", external_id: "o", name: "P", access_token: "a")

    post social_account_mode_url(account), params: { post_mode: "direct" }
    assert_equal "direct", account.reload.post_mode

    post social_account_mode_url(account), params: { post_mode: "everyone" }
    assert_equal "direct", account.reload.post_mode
    follow_redirect!
    assert_select ".flash-alert", /inbox drafts or direct posts/
  end

  test "approvals asks who can see a TikTok direct post, and passes the choice on" do
    account = projects(:promesas).social_accounts.create!(platform: "tiktok", external_id: "o", name: "Promesas", username: "promesas.app",
                                                          access_token: "a", post_mode: "direct", privacy_options: %w[PUBLIC_TO_EVERYONE SELF_ONLY])
    story = stories(:one)
    story.update_columns(video_url: "https://cdn.example.com/final.mp4")
    draft = Post.create!(story: story, caption: "Hi")

    get approvals_url
    assert_select "select[name=?] option", "tiktok_privacy[#{account.id}]", count: 3
    assert_select "select[name=?] option[selected]", "tiktok_privacy[#{account.id}]", count: 0

    post approve_post_url(draft), params: { caption: "Hi", when: "now", social_account_ids: [ account.id ] }
    assert draft.reload.pending?

    post approve_post_url(draft), params: { caption: "Hi", when: "now", social_account_ids: [ account.id ],
                                            tiktok_privacy: { account.id => "SELF_ONLY" } }
    assert draft.reload.scheduled?
    assert_equal "SELF_ONLY", draft.post_targets.first.privacy_level
  end
end
