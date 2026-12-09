require "httparty"

# Reads from the Serenity API (serenity-api). Today that's only the verse of
# the day: the team's pick for a date, with its explanation, in English or
# Spanish. The endpoint is public, so no token is needed.
#
#   SerenityClient.verse_of_the_day(locale: "es")
#   # => #<struct reference="Efesios 1:11-12", text="En él…", explanation="Pablo…", …>
#
# SERENITY_API_URL points it somewhere else, e.g. a local serenity-api:
#   SERENITY_API_URL=http://host.docker.internal:3001/api/v1
class SerenityClient
  class Error < StandardError; end

  DEFAULT_BASE_URL = "https://serenity-api-da5d188219d5.herokuapp.com/api/v1"
  LOCALES = %w[en es].freeze

  Verse = Struct.new(:reference, :text, :explanation, :translation, :locale, :shown_on, keyword_init: true) do
    # Reference, verse and explanation as one block, ready to use as a source.
    def to_source_text
      [ reference, text, explanation ].compact_blank.join("\n\n")
    end
  end

  def self.base_url
    ENV.fetch("SERENITY_API_URL", DEFAULT_BASE_URL).delete_suffix("/")
  end

  # The verse of the day for "today" in time_zone (the studio's by default),
  # so a 9 pm New York request doesn't get tomorrow's UTC verse. With date:,
  # the verse planned for that day (the API answers 404 if none is planned).
  def self.verse_of_the_day(locale: "en", time_zone: Rails.application.config.x.studio_time_zone, date: nil)
    locale = locale.to_s
    raise ArgumentError, "locale must be one of #{LOCALES.join(", ")}" unless LOCALES.include?(locale)

    query = { locale: locale, time_zone: time_zone }
    query[:date] = date.to_date.iso8601 if date
    response = HTTParty.get(
      "#{base_url}/verses/his_will_guest",
      query: query,
      headers: { "Accept" => "application/json" },
      timeout: 15
    )
    body = response.parsed_response
    body = {} unless body.is_a?(Hash)

    unless response.success? && body["verse"].is_a?(Hash)
      raise Error, "Serenity API verse of the day failed (#{response.code}): #{body["error"] || response.body.to_s.truncate(200)}"
    end

    # An API without the date option ignores it and answers with today's verse.
    if date && body["shown_on"].to_s != date.to_date.iso8601
      raise Error, "Serenity API answered with the verse for #{body["shown_on"].presence || "another day"} instead of " \
                   "#{date.to_date.iso8601}. Its date option may not be deployed yet."
    end

    verse = body["verse"]
    Verse.new(
      reference: verse["reference"],
      text: verse["text"],
      explanation: verse["explanation"],
      translation: verse["translation"],
      locale: verse["locale"],
      shown_on: body["shown_on"]
    )
  rescue Net::OpenTimeout, Net::ReadTimeout, SocketError, Errno::ECONNREFUSED => e
    raise Error, "Couldn't reach the Serenity API at #{base_url}: #{e.message}"
  end
end
