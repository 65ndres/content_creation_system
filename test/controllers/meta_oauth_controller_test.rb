require "test_helper"
require "minitest/mock"

class MetaOauthControllerTest < ActionDispatch::IntegrationTest
  PAGES = [
    { id: "200", name: "Promesas", access_token: "page-token-200",
      instagram: { id: "17841400000000200", username: "promesas.app", name: "Promesas" } },
    { id: "300", name: "Old Page", access_token: "page-token-300", instagram: nil }
  ].freeze

  setup do
    @saved_env = ENV.to_h.slice("META_APP_ID", "META_APP_SECRET")
    ENV["META_APP_ID"] = "123"
    ENV["META_APP_SECRET"] = "shh"
  end

  teardown do
    %w[META_APP_ID META_APP_SECRET].each { |key| ENV[key] = @saved_env[key] }
  end

  test "settings lists linked accounts and the connect button" do
    get project_settings_url

    assert_select ".settings-social .account-row", count: 2
    assert_select ".settings-social .account-row strong", text: "@promesas.app"
    assert_select "form[action=?] button:not([disabled])", connect_meta_path, text: "Connect Facebook and Instagram"
  end

  test "the connect button is off until the Meta app is configured" do
    ENV["META_APP_ID"] = nil

    get project_settings_url
    assert_select "form[action=?] button[disabled]", connect_meta_path
    assert_select ".settings-social code", text: "META_APP_ID"

    post connect_meta_url
    assert_redirected_to project_settings_url
  end

  test "connect sends you to Facebook and the callback brings you to the picker" do
    post connect_meta_url
    assert_response :redirect
    location = URI(response.location)
    assert_equal "www.facebook.com", location.host
    state = Rack::Utils.parse_query(location.query)["state"]

    MetaClient.stub(:exchange_code, ->(code) { assert_equal "the-code", code; "user-token" }) do
      get meta_callback_url(project: nil), params: { code: "the-code", state: state }
    end
    assert_redirected_to pick_meta_accounts_url

    MetaClient.stub(:pages, ->(token) { assert_equal "user-token", token; PAGES }) do
      get pick_meta_accounts_url
    end
    assert_response :success
    assert_select "input[name='page_ids[]'][value='200']"
    assert_select "input[name='instagram_ids[]'][value='17841400000000200']"
    assert_select ".pick-page", text: /No Instagram professional account/
  end

  test "a callback with the wrong state or a cancel links nothing" do
    post connect_meta_url

    get meta_callback_url(project: nil), params: { code: "x", state: "forged" }
    assert_redirected_to project_settings_url
    follow_redirect!
    assert_select ".flash-alert", /didn't match/

    get meta_callback_url(project: nil), params: { error: "access_denied" }
    assert_redirected_to root_url(project: nil)
  end

  test "linking stores the picked Page and Instagram account with the Page token" do
    sign_in_to_facebook

    assert_difference -> { SocialAccount.count }, 2 do
      MetaClient.stub(:pages, PAGES) do
        post link_meta_accounts_url, params: { page_ids: [ "200" ], instagram_ids: [ "17841400000000200" ] }
      end
    end

    assert_redirected_to project_settings_url
    instagram = projects(:promesas).social_accounts.find_by!(platform: "instagram", external_id: "17841400000000200")
    assert_equal "promesas.app", instagram.username
    assert_equal "200", instagram.page_id
    assert_equal "page-token-200", instagram.access_token
    assert_not_equal "page-token-200", SocialAccount.connection.select_value("SELECT access_token FROM social_accounts WHERE id = #{instagram.id}")

    MetaClient.stub(:pages, PAGES) { get pick_meta_accounts_url }
    assert_redirected_to project_settings_url
  end

  test "removing an account" do
    account = social_accounts(:promesas_facebook)

    post remove_social_account_url(account)

    assert_redirected_to project_settings_url
    assert_not SocialAccount.exists?(account.id)
  end

  private

  def sign_in_to_facebook
    post connect_meta_url
    state = Rack::Utils.parse_query(URI(response.location).query)["state"]
    MetaClient.stub(:exchange_code, "user-token") { get meta_callback_url(project: nil), params: { code: "c", state: state } }
  end
end
