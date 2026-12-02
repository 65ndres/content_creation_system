class SourcesController < ActionController::Base
  include ProjectScoped

  # index is a dashboard page; generate/create answer the New source composer with JSON.
  layout -> { action_name == "index" ? "dashboard" : false }
  wrap_parameters false

  def index
    @sources = @project.sources.order(created_at: :desc)
    @story_counts = Story.where(source_id: @sources.select(:id)).group(:source_id).count
  end

  def generate
    prompt = params[:prompt].to_s.strip
    if prompt.blank?
      return render json: { error: "Type something before sending it to ChatGPT." }, status: :unprocessable_entity
    end

    text = ChatGPTClient.generate_source_text(prompt)
    render json: { text: text }
  rescue StandardError => e
    Rails.logger.error("SourcesController#generate failed: #{e.message}")
    render json: { error: e.message }, status: :unprocessable_entity
  end

  def create
    text = params[:text].to_s.strip
    if text.blank?
      return render json: { error: "Source text is empty." }, status: :unprocessable_entity
    end

    source = @project.sources.create!(text: text)
    render json: { id: source.id }
  rescue StandardError => e
    Rails.logger.error("SourcesController#create failed: #{e.message}")
    render json: { error: e.message }, status: :unprocessable_entity
  end
end
