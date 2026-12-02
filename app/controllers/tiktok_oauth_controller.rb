# Links a TikTok account to a project through TikTok Login (Desktop flow with
# PKCE, so http://localhost works as the redirect): start → TikTok → callback.
class TiktokOauthController < ActionController::Base
  include ProjectScoped

  layout "dashboard"
  skip_before_action :set_project, only: :callback

  def start
    state = SecureRandom.hex(16)
    verifier = SecureRandom.urlsafe_base64(48)
    session[:tiktok_oauth] = { "state" => state, "verifier" => verifier, "project" => @project.slug }
    redirect_to TiktokClient.authorize_url(state: state, code_verifier: verifier), allow_other_host: true
  rescue TiktokClient::NotConfigured => e
    redirect_to project_settings_path, alert: e.message
  end

  def callback
    pending = session.delete(:tiktok_oauth) || {}
    project = Project.find_by(slug: pending["project"])
    return redirect_to(root_path, alert: "That TikTok sign-in expired. Start again from Settings.") unless project
    settings = project_settings_path(project: project)

    return redirect_to(settings, alert: "TikTok sign-in was cancelled.") if params[:error].present?
    unless params[:state].present? && ActiveSupport::SecurityUtils.secure_compare(params[:state].to_s, pending["state"].to_s)
      return redirect_to(settings, alert: "That TikTok sign-in didn't match. Start again.")
    end

    tokens = TiktokClient.exchange_code(params[:code].to_s, code_verifier: pending["verifier"].to_s)
    unless tokens["scope"].to_s.split(",").include?("video.upload")
      return redirect_to(settings, alert: "TikTok didn't grant permission to upload videos. Connect again and allow it.")
    end

    info = TiktokClient.creator_info(tokens["access_token"]) rescue {}
    account = project.social_accounts.find_or_initialize_by(platform: "tiktok", external_id: tokens.fetch("open_id").to_s)
    account.assign_attributes(TiktokClient.token_attributes(tokens))
    account.assign_attributes(
      name: info[:nickname].presence || info[:username].presence || account.name.presence || "TikTok",
      username: info[:username].presence || account.username,
      privacy_options: info[:privacy_options].presence || account.privacy_options
    )
    account.save!
    redirect_to settings, notice: "Linked TikTok #{account.handle}."
  rescue TiktokClient::Error => e
    redirect_to settings || root_path, alert: e.message
  end

  def update_mode
    account = @project.social_accounts.where(platform: "tiktok").find(params[:id])
    account.update!(post_mode: params[:post_mode])
    label = account.post_mode == "direct" ? "posts directly" : "sends drafts to the TikTok inbox"
    redirect_to project_settings_path, notice: "TikTok #{account.handle} now #{label}."
  rescue ActiveRecord::RecordInvalid
    redirect_to project_settings_path, alert: "Choose inbox drafts or direct posts."
  end
end
