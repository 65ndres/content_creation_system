# Links a project's Facebook Pages and Instagram accounts through Facebook
# Login: start → Facebook → callback → pick accounts → link.
#
# The long-lived user token lives only in the (encrypted) session between the
# callback and the pick; linked accounts keep their own Page tokens.
class MetaOauthController < ActionController::Base
  include ProjectScoped

  layout "dashboard"
  skip_before_action :set_project, only: :callback

  def start
    state = SecureRandom.hex(16)
    session[:meta_oauth] = { "state" => state, "project" => @project.slug }
    redirect_to MetaClient.authorize_url(state: state), allow_other_host: true
  rescue MetaClient::NotConfigured => e
    redirect_to project_settings_path, alert: e.message
  end

  def callback
    pending = session.delete(:meta_oauth) || {}
    project = Project.find_by(slug: pending["project"])
    return redirect_to(root_path, alert: "That Facebook sign-in expired. Start again from Settings.") unless project
    settings = project_settings_path(project: project)

    if params[:error].present?
      return redirect_to(settings, alert: "Facebook sign-in was cancelled.")
    end
    unless params[:state].present? && ActiveSupport::SecurityUtils.secure_compare(params[:state].to_s, pending["state"].to_s)
      return redirect_to(settings, alert: "That Facebook sign-in didn't match. Start again.")
    end

    session[:meta_user_token] = MetaClient.exchange_code(params[:code].to_s)
    redirect_to pick_meta_accounts_path(project: project)
  rescue MetaClient::Error => e
    redirect_to settings || root_path, alert: e.message
  end

  def pick
    token = session[:meta_user_token]
    return redirect_to(project_settings_path, alert: "Connect Facebook first.") if token.blank?

    @pages = MetaClient.pages(token)
    @linked = @project.social_accounts.pluck(:platform, :external_id).map { |p, id| "#{p}:#{id}" }.to_set
  rescue MetaClient::Error => e
    redirect_to project_settings_path, alert: e.message
  end

  def link
    token = session[:meta_user_token]
    return redirect_to(project_settings_path, alert: "Connect Facebook first.") if token.blank?

    page_ids = Array(params[:page_ids]).map(&:to_s)
    instagram_ids = Array(params[:instagram_ids]).map(&:to_s)
    linked = 0

    SocialAccount.transaction do
      MetaClient.pages(token).each do |page|
        if page_ids.include?(page[:id])
          link_account("facebook", page[:id], name: page[:name], page_id: page[:id], token: page[:access_token])
          linked += 1
        end
        ig = page[:instagram]
        if ig && instagram_ids.include?(ig[:id])
          link_account("instagram", ig[:id], name: ig[:name], username: ig[:username], page_id: page[:id], token: page[:access_token])
          linked += 1
        end
      end
    end

    session.delete(:meta_user_token)
    notice = linked.zero? ? "No accounts picked." : "Linked #{ActionController::Base.helpers.pluralize(linked, 'account')}."
    redirect_to project_settings_path, notice: notice
  rescue MetaClient::Error => e
    redirect_to project_settings_path, alert: e.message
  end

  def remove
    account = @project.social_accounts.find(params[:id])
    account.destroy!
    redirect_to project_settings_path, notice: "Removed #{account.platform_label} #{account.handle}."
  end

  private

  def link_account(platform, external_id, name:, token:, page_id:, username: nil)
    account = @project.social_accounts.find_or_initialize_by(platform: platform, external_id: external_id)
    account.update!(name: name.presence || external_id, username: username, page_id: page_id, access_token: token)
  end
end
