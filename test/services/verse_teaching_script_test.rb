require "test_helper"

class VerseTeachingScriptTest < ActiveSupport::TestCase
  EN = <<~TEXT
    Ephesians 1:11-12

    In him, I say, for by our union with him we became God’s heritage, having from the first been destined for this in the intention of him who, in all that happens, is carrying out his own fixed purpose; that we should enhance his glory – we who have been the first to rest our hopes on the Christ.

    Paul is writing to the church in Ephesus, praising God for everything He gives through Jesus. He says that, joined to Christ, believers have become God's own treasured people, part of a plan God had all along. Your life is held within His good purposes, and as you trust Christ, your life can show how good and glorious God is.
  TEXT

  ES = <<~TEXT
    Efesios 1:11-12

    En él digo, en quien asimismo tuvimos suerte, habiendo sido predestinados conforme al propósito del que hace todas las cosas según el consejo de su voluntad, para que seamos para alabanza de su gloria, nosotros que antes esperamos en Cristo.

    Pablo escribe a los creyentes de Éfeso y celebra todo lo que Dios ha regalado a quienes están unidos a Cristo. Por eso tu vida también tiene un propósito.
  TEXT

  test "the reference, then the verse and the teaching word for word, in pages that fit the card" do
    script = VerseTeachingScript.new(EN)
    scenes = script.scenes

    assert_equal "Ephesians chapter 1, verses 11 to 12.", scenes.first[:text]
    verse, teaching = scenes.drop(1).partition { |scene| scene[:section] == :verse }
    assert_equal script.verse, verse.map { |scene| scene[:text] }.join(" ")
    assert_equal script.teaching, teaching.map { |scene| scene[:text] }.join(" ")
    assert scenes.all? { |scene| scene[:text].length <= VerseTeachingScript::MAX_SCENE_CHARS }
    assert_equal scenes.map { |scene| scene[:section] }, scenes.map { |scene| scene[:section] }.sort_by { |s| s == :verse ? 0 : 1 }
  end

  test "headings follow the scene's part, in the verse's language" do
    en = VerseTeachingScript.new(EN)
    first_teaching = en.scenes.index { |scene| scene[:section] == :teaching }
    assert_equal "Verse of the day", en.heading_for_index(0)
    assert_equal "Verse of the day", en.heading_for_index(first_teaching - 1)
    assert_equal "Teaching of the day", en.heading_for_index(first_teaching)

    es = VerseTeachingScript.new(ES)
    assert_equal "es", es.locale
    assert_equal "Efesios capítulo 1, versículos 11 al 12.", es.spoken_reference
    assert_equal "Enseñanza del día", es.heading_for_index(es.scenes.size - 1)
  end

  test "spoken references read numbered books, single verses and psalms the way a narrator does" do
    spoken = ->(reference, body = "the Lord is good and his love endures") { VerseTeachingScript.new("#{reference}\n\n#{body}\n\n#{body}").spoken_reference }

    assert_equal "First Corinthians chapter 13, verses 4 to 7.", spoken.("1 Corinthians 13:4-7")
    assert_equal "Primera de Corintios capítulo 13, versículos 4 al 7.", spoken.("1 Corintios 13:4-7")
    assert_equal "Segundo de Reyes capítulo 2, versículo 9.", spoken.("2 Reyes 2:9")
    assert_equal "John chapter 3, verse 16.", spoken.("John 3:16")
    assert_equal "Psalm 23, verses 1 to 3.", spoken.("Psalms 23:1-3")
    assert_equal "Salmo 23, versículo 1.", spoken.("Salmos 23:1")
    # Job is spelled the same in both languages: the words decide.
    assert_equal "Job capítulo 19, versículo 25.", spoken.("Job 19:25", "Yo sé que mi Redentor vive y que al fin se levantará sobre el polvo")
  end

  test "a source without a teaching is not valid" do
    assert_not VerseTeachingScript.new("John 3:16\n\nFor God so loved the world").valid?
  end

  test "a card video has two scenes: the whole verse, then the whole teaching" do
    script = VerseTeachingScript.new(EN, cards: true)

    assert_equal [ :verse, :teaching ], script.scenes.map { |scene| scene[:section] }
    assert_equal script.verse, script.scenes.first[:text]
    assert_equal script.teaching, script.scenes.last[:text]
    assert_equal [ "Verse of the day", "Teaching of the day" ], [ 0, 1 ].map { |i| script.heading_for_index(i) }
  end
end
