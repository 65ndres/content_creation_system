# Verse video: pick a date and language, preview Serenity's verse of the day for
# it, and turn it into one karaoke video, the verse then its teaching (a story of
# the project's verse + teaching story type, see VerseTeachingScript).
# Verse videos always draw their images with Lucid Origin, whatever the
# project's default image model is.
class VerseVideosController < ActionController::Base
  include ProjectScoped

  layout "dashboard"
  before_action :load_form

  def new
    return unless params[:date].present?

    fetch_verse
  end

  def create
    return render(:new, status: :unprocessable_entity) unless fetch_verse

    source = @project.sources.create!(text: @verse.to_source_text)
    story = Story.create!(
      @project.new_story.attributes.slice("video_generation_model")
        .merge(story_type: @story_type, source: source, auto_produce: true,
               image_generation_model: LeonardoClient::DEFAULT_IMAGE_MODEL)
    )
    redirect_to story_path(story), notice: "#{@verse.reference} is in the story queue."
  rescue ActiveRecord::RecordInvalid => e
    @error = e.record.errors.full_messages.to_sentence
    render :new, status: :unprocessable_entity
  end

  private

  def load_form
    @story_type = @project.story_types.order(:id).find(&:verse_teaching?)
    @date = parse_date(params[:date]) || Time.current.in_time_zone(Rails.application.config.x.studio_time_zone).to_date
    @locale = SerenityClient::LOCALES.include?(params[:locale]) ? params[:locale] : "en"
  end

  # Fills @verse and @script, or @error. True when the verse can become a video.
  def fetch_verse
    if params[:date].present? && parse_date(params[:date]).nil?
      @error = "Pick a valid date."
      return false
    end
    if @story_type.nil?
      @error = "This project has no verse + teaching story type."
      return false
    end

    @verse = SerenityClient.verse_of_the_day(locale: @locale, date: @date)
    @script = VerseTeachingScript.new(@verse.to_source_text)
    unless @script.valid?
      @error = "#{@verse.reference} has no teaching yet. Add its explanation in Serenity's admin (Verses), then try again."
      return false
    end
    true
  rescue SerenityClient::Error => e
    Rails.logger.error("VerseVideosController failed: #{e.message}")
    @error = e.message.include?("(404)") ? "Serenity has no verse planned for #{@date.strftime("%B %-d, %Y")}." : e.message
    false
  end

  def parse_date(value)
    Date.iso8601(value.to_s)
  rescue Date::Error
    nil
  end
end
