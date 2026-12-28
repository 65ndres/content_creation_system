# The script of a "verse + teaching" karaoke video, built straight from a
# Serenity verse of the day (no ChatGPT, so Scripture and teaching are word for
# word what Serenity has):
#
#   1. the reference as a narrator says it ("Ephesians chapter 1, verses 11 to 12.")
#   2. the verse, in caption pages
#   3. the teaching (Serenity's explanation), in caption pages
#
# Parts 1 and 2 show the "Verse of the day" heading, part 3 "Teaching of the day"
# (the headings of serenity-api's admin cards), in the verse's language.
#
# The source is SerenityClient::Verse#to_source_text: reference, verse and
# teaching separated by blank lines.
#
# A card video (cards: true, StoryType#verse_cards?) has just two scenes: the
# verse, then the teaching, each one card with the whole text.
#
#   script = VerseTeachingScript.new(source.text)
#   script.scenes   # => [{ text: "Ephesians chapter 1, …", section: :verse }, …, { text: "Paul is …", section: :teaching }]
class VerseTeachingScript
  HEADINGS = {
    "en" => { verse: "Verse of the day", teaching: "Teaching of the day" },
    "es" => { verse: "Versículo del día", teaching: "Enseñanza del día" }
  }.freeze

  # Caption pages are cut at sentence ends, then clauses, then words, to fit this.
  MAX_SCENE_CHARS = 150
  MIN_SCENE_CHARS = 30

  # Book names as serenity-api writes them (config/locales/books.*.yml), minus the
  # numbered ones, which are read with an ordinal (ORDINALS).
  EN_BOOKS = %w[
    Genesis Exodus Leviticus Numbers Deuteronomy Joshua Judges Ruth Samuel Kings Chronicles Ezra Nehemiah
    Esther Job Psalms Psalm Proverbs Ecclesiastes Isaiah Jeremiah Lamentations Ezekiel Daniel Hosea Joel Amos
    Obadiah Jonah Micah Nahum Habakkuk Zephaniah Haggai Zechariah Malachi Matthew Mark Luke John Acts Romans
    Corinthians Galatians Ephesians Philippians Colossians Thessalonians Timothy Titus Philemon Hebrews James
    Peter Jude Revelation
  ].to_set.merge([ "Song of Songs", "Song of Solomon" ]).freeze
  ES_BOOKS = %w[
    Génesis Éxodo Levítico Números Deuteronomio Josué Jueces Rut Samuel Reyes Crónicas Esdras Nehemías Ester
    Job Salmos Salmo Proverbios Eclesiastés Isaías Jeremías Lamentaciones Ezequiel Daniel Oseas Joel Amós
    Abdías Jonás Miqueas Nahúm Habacuc Sofonías Hageo Zacarías Malaquías Mateo Marcos Lucas Juan Hechos
    Romanos Corintios Gálatas Efesios Filipenses Colosenses Tesalonicenses Timoteo Tito Filemón Hebreos
    Santiago Pedro Judas Apocalipsis
  ].to_set.merge([ "Cantar de los Cantares" ]).freeze

  ORDINALS = {
    "en" => { "1" => "First", "2" => "Second", "3" => "Third" },
    # "Primera de Corintios" for the letters, "Primero de Reyes" for the history books.
    "es" => { "1" => %w[Primero Primera], "2" => %w[Segundo Segunda], "3" => %w[Tercero Tercera] }
  }.freeze
  ES_MASCULINE_BOOKS = %w[Samuel Reyes Crónicas].freeze
  # A psalm is read by its number: "Psalm 23, verses 1 to 3."
  PSALMS = %w[Psalm Psalms Salmo Salmos].freeze
  ES_WORDS = %w[el la los las que de del y en por para con su sus es una un él ella nos al se].freeze
  EN_WORDS = %w[the and of to in that is for his he who you your with be as by on are we].freeze

  REFERENCE = /\A(?:(?<ordinal>[123])\s+)?(?<book>\D+?)\s+(?<chapter>\d+):(?<verse>\d+)(?:\s*[-–]\s*(?<verse_end>\d+))?\z/

  attr_reader :reference, :verse, :teaching

  def initialize(source_text, cards: false)
    @cards = cards
    blocks = source_text.to_s.strip.split(/\n\s*\n/).map { |block| block.gsub(/\s+/, " ").strip }.reject(&:blank?)
    @reference = blocks[0].to_s
    @verse = blocks[1].to_s
    @teaching = blocks.drop(2).join(" ")
  end

  def valid?
    reference.present? && verse.present? && teaching.present?
  end

  def locale
    @locale ||= detect_locale
  end

  def heading(section)
    HEADINGS.fetch(locale).fetch(section)
  end

  # Every caption page in order, with its part of the video.
  def scenes
    return [ { text: verse, section: :verse }, { text: teaching, section: :teaching } ] if @cards

    [ { text: spoken_reference, section: :verse } ] +
      pages(verse).map { |text| { text: text, section: :verse } } +
      pages(teaching).map { |text| { text: text, section: :teaching } }
  end

  # The heading for the scene at index (scenes in id order).
  def heading_for_index(index)
    verse_count = @cards ? 1 : 1 + pages(verse).size
    heading(index < verse_count ? :verse : :teaching)
  end

  # The narration as one text: the story's script.
  def story_text
    scenes.map { |scene| scene[:text] }.join("\n\n")
  end

  # "Ephesians 1:11-12" -> "Ephesians chapter 1, verses 11 to 12."
  # Anything it can't parse is read as written.
  def spoken_reference
    match = REFERENCE.match(reference)
    return reference.end_with?(".") ? reference : "#{reference}." unless match

    book = spoken_book(match[:ordinal], match[:book])
    psalm = PSALMS.include?(match[:book])
    if locale == "es"
      verses = match[:verse_end] ? "versículos #{match[:verse]} al #{match[:verse_end]}" : "versículo #{match[:verse]}"
      psalm ? "Salmo #{match[:chapter]}, #{verses}." : "#{book} capítulo #{match[:chapter]}, #{verses}."
    else
      verses = match[:verse_end] ? "verses #{match[:verse]} to #{match[:verse_end]}" : "verse #{match[:verse]}"
      psalm ? "Psalm #{match[:chapter]}, #{verses}." : "#{book} chapter #{match[:chapter]}, #{verses}."
    end
  end

  private

  def spoken_book(ordinal, book)
    return book if ordinal.blank?

    if locale == "es"
      masculine, feminine = ORDINALS["es"].fetch(ordinal)
      "#{ES_MASCULINE_BOOKS.include?(book) ? masculine : feminine} de #{book}"
    else
      "#{ORDINALS["en"].fetch(ordinal)} #{book}"
    end
  end

  # From the book name, or for names both languages share (Job, Daniel, Joel,
  # Samuel) from the most common short words.
  def detect_locale
    book = REFERENCE.match(reference)&.[](:book).to_s
    in_en = EN_BOOKS.include?(book)
    in_es = ES_BOOKS.include?(book)
    return "en" if in_en && !in_es
    return "es" if in_es && !in_en

    words = "#{verse} #{teaching}".downcase.scan(/[[:alpha:]]+/)
    words.count { |word| ES_WORDS.include?(word) } > words.count { |word| EN_WORDS.include?(word) } ? "es" : "en"
  end

  # Whole sentences packed into pages; a sentence too long for one page is cut
  # at clause marks, then between words. A very short last page joins the one before.
  def pages(text)
    pieces = sentences(text).flat_map { |sentence| fit(sentence) }
    out = pack(pieces)
    if out.size > 1 && out.last.length < MIN_SCENE_CHARS && "#{out[-2]} #{out[-1]}".length <= MAX_SCENE_CHARS + MIN_SCENE_CHARS
      tail = out.pop
      out[-1] = "#{out.last} #{tail}"
    end
    out
  end

  def sentences(text)
    text.split(/(?:(?<=[.!?;:])|(?<=[.!?;:]["”’»)]))\s+/).map(&:strip).reject(&:blank?)
  end

  def fit(sentence)
    return [ sentence ] if sentence.length <= MAX_SCENE_CHARS

    clauses = sentence.split(/(?<=[,—–])\s+/)
    return pack(sentence.split(" ")) if clauses.size < 2

    pack(clauses).flat_map { |part| part.length > MAX_SCENE_CHARS ? pack(part.split(" ")) : [ part ] }
  end

  # Joins neighbours while the result fits on a page.
  def pack(parts)
    parts.each_with_object([]) do |part, out|
      if out.any? && "#{out.last} #{part}".length <= MAX_SCENE_CHARS
        out[-1] = "#{out.last} #{part}"
      else
        out << part
      end
    end
  end
end
