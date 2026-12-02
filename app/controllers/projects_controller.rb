class ProjectsController < ActionController::Base
  include ProjectScoped

  layout "dashboard"
  skip_before_action :set_project, only: [ :home, :index, :create ]

  # / opens the project used last, or the first one.
  def home
    project = Project.find_by(slug: session[:project]) || Project.order(:id).first
    project ? redirect_to(stories_path(project: project)) : redirect_to(projects_path)
  end

  def index
    @projects = Project.order(:id)
    @new_project = Project.new
  end

  def create
    @new_project = Project.new(params.fetch(:new_project, {}).permit(:name))
    if @new_project.save
      redirect_to project_settings_path(project: @new_project), notice: "Created “#{@new_project.name}”."
    else
      @projects = Project.order(:id)
      render :index, status: :unprocessable_entity
    end
  end

  def edit
    load_settings_form
  end

  def update
    if @project.update(settings_params)
      redirect_to project_settings_path, notice: "Settings saved."
    else
      load_settings_form
      render :edit, status: :unprocessable_entity
    end
  end

  private

  def load_settings_form
    @story_types = @project.story_types.order(:name)
    @outro_videos = @project.outro_videos.order(:name)
    @image_models = LeonardoClient::IMAGE_MODEL_CHOICES
    @video_models = LeonardoClient::VIDEO_MODEL_CHOICES
  end

  def settings_params
    # Not :project: that name is taken by the slug in the URL (/projects/:project/settings).
    params.require(:settings).permit(
      :name,
      :accent_color,
      :default_story_type_id,
      :default_image_generation_model,
      :default_video_generation_model,
      :default_auto_produce,
      :default_voice_id,
      :default_outro_video_id,
      :caption_style
    )
  end
end
