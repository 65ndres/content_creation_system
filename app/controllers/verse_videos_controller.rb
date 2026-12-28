# Verse video: pick a date, a language and a style, preview Serenity's verse of
# the day for it, and turn it into one video, the verse then its teaching (a
# story of the project's verse + teaching story type for that style, see
# VerseTeachingScript): karaoke, narrated word by word, or the 10-second cards
# over music (StoryType#verse_cards?).
# Verse videos always draw their images with Lucid Origin, whatever the
# project's default image model is.
class VerseVideosController < ActionController::Base
  include ProjectScoped

  layout "dashboard"
  before_action :load_form

  STYLES = { "karaoke" => "Karaoke (narrated)", "cards" => "10-second cards (music)" }.freeze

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
    @verse_types = @project.story_types.order(:id).select(&:verse_teaching?)
    @styles = STYLES.select { |style, _| @verse_types.any? { |type| type.verse_cards? == (style == "cards") } }
    @style = @styles.key?(params[:style]) ? params[:style] : @styles.keys.first
    @story_type = @verse_types.find { |type| type.verse_cards? == (@style == "cards") } || @verse_types.first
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
    @script = VerseTeachingScript.new(@verse.to_source_text, cards: @story_type.verse_cards?)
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
