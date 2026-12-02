# For controllers whose routes sit under /projects/:project. Loads the project
# (404 if the slug is unknown), remembers it for the root redirect, and passes
# its slug to every URL helper so views can call stories_path and friends as-is.
# Links to routes outside a project (projects_path, media) pass project: nil,
# or the slug tags along as ?project=.
module ProjectScoped
  extend ActiveSupport::Concern

  included do
    before_action :set_project
    helper_method :current_project
  end

  private

  def current_project
    @project
  end

  def set_project
    @project = Project.find_by!(slug: params[:project])
    session[:project] = @project.slug
  end

  def default_url_options
    @project ? super.merge(project: @project.slug) : super
  end
end
