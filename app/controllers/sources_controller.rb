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

  # Today's Serenity verse and explanation, for the New source composer.
  def verse_of_the_day
    locale = SerenityClient::LOCALES.include?(params[:locale]) ? params[:locale] : "en"
    verse = SerenityClient.verse_of_the_day(locale: locale)
    render json: verse.to_h.merge(text_for_source: verse.to_source_text)
  rescue SerenityClient::Error => e
    Rails.logger.error("SourcesController#verse_of_the_day failed: #{e.message}")
    render json: { error: e.message }, status: :bad_gateway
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
