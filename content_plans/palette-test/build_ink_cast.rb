# The ink comic cast (CastMember style "ink"): every character of the week of
# Dec 28 drawn as an ink-style portrait on Nano Banana 2, with three of our own
# Phoenix pictures (style-refs/phoenix/) as style examples. No story type uses
# the "ink" style yet, so nothing else changes. Characters that already have a
# portrait are skipped (REDRAW=Name,Name to draw some again).
#   bin/rails runner content_plans/palette-test/build_ink_cast.rb
load Rails.root.join("content_plans/palette-test/ink_style.rb").to_s

project = Project.find_by!(name: "Promesas")

# name => [aliases, look, anime-iron portrait to keep the face from (optional)]
CAST = {
  "Jesus" => [ %w[Christ], "a man of about thirty with long wavy brown hair, a full brown beard, and warm brown eyes, in a long bone white tunic with a copper mantle over one shoulder, and leather sandals" ],
  "Peter" => [ [ "Simon Peter", "Saint Peter", "Simon son of John" ], "a broad-shouldered fisherman of about fifty with short curly gray-white hair, a full rounded gray-white beard, and a weathered face, in a steel blue tunic with a rope belt and a leather brown cloak" ],
  "John the Apostle" => [ [ "the beloved disciple", "the disciple whom Jesus loved", "John son of Zebedee" ], "a gentle young man of about twenty with a smooth beardless face, shoulder-length wavy copper brown hair, and soft brown eyes, in a pale gold tunic and a steel blue cloak" ],
  "Young Galilean disciple" => [ [ "Unnamed Galilean Disciple One" ], "a lean young fisherman of about twenty-five with thick curly black hair to the nape, a close-trimmed black beard, and olive skin, in a deep teal knee-length tunic with an antique gold sash and a bone white shoulder wrap" ],
  "Older Galilean disciple" => [ [ "Unnamed Galilean Disciple Two" ], "a sturdy fisherman of about forty with wavy dark brown hair graying at the temples, a short full dark brown beard with gray flecks, and thick brows, in a slate teal tunic with a copper belt and a leather brown cloak, a coil of rope at his belt" ],
  "the Virgin Mary" => [ [ "Our Lady", "the Blessed Mother", "Mother of Jesus" ], "a young woman of about twenty with a gentle oval face, warm brown eyes, and long dark brown hair under a steel blue mantle over her head and shoulders, in a long bone white dress" ],
  "Baby Jesus" => [ [ "the Christ Child", "the newborn Jesus" ], "the newborn baby Jesus, a few weeks old, with a small round smooth baby face, a little dark hair, and closed peaceful eyes, wrapped in bone white swaddling cloths; a tiny baby only, never a child or a man" ],
  "Child Jesus" => [ [ "the young child Jesus" ], "the child Jesus at about two years old, a small toddler with short dark brown curly hair, round cheeks, and bright brown eyes, in a plain bone white tunic, barefoot; a small child only, no beard" ],
  "Elder Wise Man" => [ [ "Elder Magus", "Elderly Wise Man" ], "an elderly wise man of about seventy, tall and slender, with deep brown skin, a long narrow face, a long silver-gray beard to his chest, and silver hair under a deep teal headcloth, in a deep teal robe with an antique gold sash and a bone white travel cloak, holding a gold vessel, no crown" ],
  "Middle Wise Man" => [ [ "Middle Magus", "Middle-Aged Wise Man" ], "a broad-shouldered wise man of about fifty with olive skin, thick brows, and a short full dark brown beard, in a copper turban, a copper robe with a steel blue sash, and a leather brown cloak, holding a carved incense box, no crown" ],
  "Young Wise Man" => [ [ "Young Magus" ], "a slim clean-shaven young wise man of about thirty with warm light brown skin (not gold or yellow) and long straight black hair under an antique gold headwrap, in a steel blue tunic with a slate teal over-robe and a leather brown cloak, holding a small sealed myrrh jar, no crown" ],
  "King Herod" => [ [ "Herod", "Herod the Great" ], "a cold, suspicious king of about fifty with narrow eyes, a curled black beard, and a thin antique gold crown, in a deep teal royal robe with antique gold trim over a copper tunic, rings on his fingers" ],
  "the praying woman" => [ [], "a woman of about thirty-five with dark hair in a low bun and a gentle face, in a long steel blue dress and a pale gold shawl" ],
  "Bishop" => [ [], "an elderly bishop of about sixty-five with a mostly bald crown, short silver-white hair at the sides, a neat silver-white beard, and a kind solemn face, in deep teal and antique gold vestments over a bone white alb, a plain bishop's mitre with no symbols, holding a metal censer on chains" ],
  "Family father" => [ [ "Family Father" ], "a sturdy man of about forty with short wavy dark brown hair, a close-cropped dark brown beard, and large work-worn hands, in a copper tunic with a slate teal outer wrap and a leather belt" ],
  "Family mother" => [ [ "Family Mother" ], "a gentle woman of about thirty-five with dark brown hair mostly under a slate teal headscarf, in a long pale gold dress and a steel blue shawl" ],
  "Family child" => [ [ "Family Child" ], "a shy boy of about eight with short tousled black hair, round cheeks, and wide dark brown eyes, in a steel blue tunic with a small copper shoulder wrap and simple sandals" ],
  # The rest of the shared cast, like the anime cast (db/seeds/cast_members.yml), in palette colors.
  "Joseph" => [ [ "Saint Joseph" ], "a strong carpenter in his thirties with short dark brown hair, a short neat dark brown beard, and kind brown eyes, in a slate teal tunic, a leather brown wool cloak, and a leather belt" ],
  "Andrew" => [ [ "Saint Andrew" ], "a lean fisherman of about forty-five with short wavy black hair, a short rounded black beard, and a friendly face, in an antique gold tunic and a slate teal cloak" ],
  "James son of Zebedee" => [ [ "James the Greater", "Saint James the Greater", "James the son of Zebedee" ], "a sturdy fisherman of about thirty-five with thick black hair, a short black beard, and intense dark eyes, in a deep teal tunic and a pale gold cloak" ],
  "Matthew" => [ [ "Levi", "Saint Matthew", "Matthew the tax collector" ], "a neat, well-groomed man of about forty with short black hair, a trimmed black beard, and sharp attentive eyes, in a deep teal tunic with an antique gold trimmed hem and a bone white cloak" ],
  "Thomas" => [ [ "Saint Thomas", "Doubting Thomas", "Didymus", "Thomas called Didymus" ], "a thoughtful man of about thirty with short messy dark hair, dark stubble, and a furrowed brow, in a steel blue tunic and a leather brown cloak" ],
  "Philip" => [ [ "Saint Philip", "Philip the Apostle" ], "a friendly man of about thirty with light brown hair, a short light brown beard, and an open smile, in a pale gold tunic and a slate teal cloak" ],
  "Bartholomew" => [ [ "Nathanael", "Saint Bartholomew" ], "a man of about thirty-five with a shaved bald head, a short dark beard, and calm dark eyes, in a copper tunic and a deep teal cloak" ],
  "James son of Alphaeus" => [ [ "James the Less", "Saint James the Less", "James the son of Alphaeus" ], "a slim, quiet man of about thirty with short straight black hair cut above his ears, a narrow face, and only a thin black chin beard (no full beard, never long hair), in an ash gray tunic and an antique gold cloak" ],
  "Jude Thaddeus" => [ [ "Jude", "Thaddeus", "Saint Jude", "Saint Jude Thaddeus" ], "a warm-faced man of about thirty-five with wavy dark brown hair and a full dark brown beard, in a deep teal tunic and a copper cloak" ],
  "Simon the Zealot" => [ [ "Simon the Cananaean", "Saint Simon", "Simon the Canaanite" ], "a rugged man of about forty with short black hair, a thick black beard, and a determined jaw, in a leather brown tunic with a copper sash and an ash gray cloak" ],
  "Judas Iscariot" => [ [ "Judas" ], "a thin man of about thirty with short reddish-brown hair, a short reddish-brown beard, and a narrow face, in an antique gold tunic and a dark slate gray cloak, with a small leather money bag at his belt" ],
  "Mary Magdalene" => [ [ "Saint Mary Magdalene", "Mary of Magdala" ], "a young woman of about twenty-five with long wavy auburn copper hair under a loose pale gold veil, in a long copper dress" ],
  "Martha" => [ [ "Saint Martha", "Martha of Bethany" ], "a practical woman of about thirty-five with dark brown hair tied back under a bone white headscarf, in an antique gold dress with a plain ash gray work apron" ],
  "Mary of Bethany" => [ [ "Mary the sister of Martha" ], "a quiet young woman of about twenty with long straight black hair under a pale gold veil, in a long slate teal dress" ],
  "Lazarus" => [ [ "Saint Lazarus", "Lazarus of Bethany" ], "a gentle man of about thirty-five with short dark brown hair and a short dark beard, in an ash gray tunic and a pale gold cloak" ],
  "John the Baptist" => [ [ "the Baptist", "Saint John the Baptist", "John the Baptizer" ], "a wiry man of about thirty with long wild dark brown hair, an untamed dark brown beard, and sun-darkened skin, in a rough leather brown camel-hair garment with a leather belt, holding a tall wooden staff" ],
  "Zechariah" => [ [ "Zacharias", "Saint Zechariah", "Zachary" ], "an elderly priest of about seventy with silver-white hair, a long silver-white beard down to his chest, and a lined face with kind tired eyes, in a long bone white linen priestly robe with a deep teal sash and a bone white priestly headdress" ],
  "Elizabeth" => [ [ "Elisabeth", "Saint Elizabeth" ], "an elderly woman of about sixty-five with gray hair under a deep teal veil and a kind lined face, in a long pale gold dress" ],
  "the angel Gabriel" => [ [ "Gabriel", "Saint Gabriel", "the archangel Gabriel" ], "a tall graceful angel with large bone white feathered wings, a calm ageless face, and long light brown hair, in a flowing bone white robe with an antique gold sash, with a flat antique gold halo disc behind his head (no glow)" ],
  "Nicodemus" => [ [ "Saint Nicodemus" ], "a dignified man of about sixty with short gray hair and a neat gray beard, in a deep teal Pharisee's robe and a bone white prayer shawl with fringes" ],
  "Zacchaeus" => [ [ "Zaccheus" ], "a short man of about forty-five with a round face, a balding head with dark hair at the sides, and a short black beard, in a fine slate teal robe with antique gold trim" ],
  "Pontius Pilate" => [ [ "Pilate" ], "a stern Roman governor of about fifty, clean-shaven, with short cropped gray hair, in a bone white toga with a broad copper border over a leather brown tunic" ],
  "Caiaphas" => [ [ "the high priest Caiaphas" ], "a proud high priest of about fifty-five with a long dark gray beard, in ornate deep teal and antique gold high-priestly robes, a jeweled breastplate, and a bone white linen turban wrapped with an antique gold band" ],
  "Paul" => [ [ "Saint Paul", "Paul the Apostle", "Saul", "Saul of Tarsus" ], "a wiry man of about forty-five, bald on top with short dark hair at the sides, a long dark pointed beard, and intense dark eyes, in a copper tunic and a deep teal cloak" ],
  "Stephen" => [ [ "Saint Stephen" ], "a bright-eyed young man of about twenty-five with short curly black hair and a beardless face, in an ash gray tunic with a copper deacon's stole over one shoulder" ],
  "Simeon" => [ [ "Saint Simeon" ], "a very old, devout man of about eighty with thin white hair and a long white beard, in a bone white robe and a prayer shawl with steel blue stripes" ],
  "Anna the prophetess" => [ [ "Anna", "the prophetess Anna", "Saint Anna" ], "a very old, prayerful woman of about eighty with white hair under a deep teal veil and a lined, joyful face, in a plain ash gray dress" ],
  "Juan Diego" => [ [ "Saint Juan Diego" ], "an Indigenous Mexican man of about fifty with straight shoulder-length black hair, a clean-shaven brown face, and humble dark eyes, in a plain steel blue tunic and a rough antique gold tilma cloak knotted at one shoulder, and simple sandals" ],
  "Our Lady of Guadalupe" => [ [ "the Virgin of Guadalupe" ], "a young mestiza woman with long dark hair and a serene downcast gaze, hands joined in prayer, in a copper dress with small antique gold flowers and a deep teal mantle covered in small antique gold stars, with flat antique gold rays around her (no glow)" ]
}.freeze

# Names a story might use that more than one character shares ("John",
# "Mary", "James"), kept like the anime cast so they only pick characters.
SHARED_ALIASES = {
  "Jesus" => [ "Jesus Christ" ],
  "John the Apostle" => [ "John", "Saint John the Apostle", "John the Evangelist" ],
  "the Virgin Mary" => [ "Mary", "the Blessed Virgin" ],
  "Mary Magdalene" => [ "Mary" ], "Mary of Bethany" => [ "Mary" ],
  "James son of Zebedee" => [ "James" ], "James son of Alphaeus" => [ "James" ],
  "John the Baptist" => [ "John" ], "Our Lady of Guadalupe" => [ "Our Lady" ]
}.freeze

# Already drawn by stills_ink_nano.rb.
DRAWN = {
  "Jesus" => [ "94eeee34-67dd-4ba7-b60f-8fcadbde9eb6", "https://cdn.leonardo.ai/users/f1924ca8-bb46-4d4c-ab92-e8397c68a023/generations/1f202a08-0eee-6730-b512-1d720512bcea/nano-banana-2_Character_design_portrait_of_Jesus_a_man_of_about_thirty_with_long_wavy_brown_ha-0.jpg" ],
  "Peter" => [ "8d97661a-46e0-490f-94f1-32eec7e80ad8", "https://cdn.leonardo.ai/users/f1924ca8-bb46-4d4c-ab92-e8397c68a023/generations/1f202a09-0baf-60a0-af93-227373287700/nano-banana-2_Character_design_portrait_of_Peter_a_broad-shouldered_fisherman_of_about_fifty_w-0.jpg" ]
}.freeze

redraw = ENV["REDRAW"].to_s.split(",").map(&:strip)
styles = InkStyle.style_references

CAST.each do |name, (aliases, look, iron)|
  member = CastMember.find_or_initialize_by(project: project, style: "ink", name: name)
  member.update!(aliases: aliases + SHARED_ALIASES.fetch(name, []), look: look)
  if DRAWN[name] && !member.portrait?
    member.update!(portrait_image_id: DRAWN[name][0], portrait_url: DRAWN[name][1])
  end
  next if member.portrait? && !redraw.include?(name)

  identity = iron && CastMember.find_by(style: "anime-iron", name: iron)
  refs = styles.dup
  note = "Reference images 1 to #{styles.size} are style examples."
  if identity&.portrait?
    refs.unshift(InkStyle.reference(identity.portrait_image_id, "GENERATED", "MID"))
    note = "Reference image 1 shows who this is: keep the same face, age, and hair, but redraw the person completely in the ink style below. Reference images 2 to #{refs.size} are style examples."
  end
  prompt = <<~TEXT.squish
    Character design portrait of #{name}: #{look}. One person only, standing, full figure from head to feet, facing the
    viewer with a calm, kind expression, both hands visible, on a plain flat pale gold background with nothing else.
    #{note} #{InkStyle::STYLE_NOTE} #{InkStyle::INK_STYLE} No text or labels.
  TEXT
  prompt = prompt.sub("standing, full figure from head to feet, facing the viewer with a calm, kind expression, both hands visible", "held in a pair of hands seen only at the edges, the whole baby clearly visible") if name == "Baby Jesus"

  url, id = InkStyle.draw(prompt, refs)
  member.update!(portrait_image_id: id, portrait_url: url, portrait_gen_id: nil)
  puts "PORTRAIT #{name} | #{url}"
end
puts "ink cast: #{CastMember.styled('ink').count} characters"
