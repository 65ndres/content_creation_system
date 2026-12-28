# Anime style for Promesas videos

Copied from the "Anime manga style gospel videos" session on Andres's Mac
(story type and test story live in the Mac's database only). The full
conversation, when it arrives, goes in `conversation.md` next to this file.

## Style chosen

A modern Japanese TV-anime film look. The reference is the X post by @Xydespair,
"Jesus vs Satan, but it's an Anime Fight"
(https://x.com/Xydespair/status/2134664813821510023). It has:
- cel-shaded characters with expressive eyes;
- painted skies with big cumulus clouds;
- warm golden light, bloom and lens flare;
- dramatic close-ups.

## Exact style text

Every image prompt starts with:

> Create a cinematic modern anime film still of...

Every image prompt ends with this style block:

> Style: modern Japanese anime film still, hand-drawn cel animation look. Clean thin dark linework, cel-shaded characters with crisp two-tone shading and soft warm rim light, expressive anime eyes with detailed glossy irises, flowing detailed hair strands. Lush hand-painted anime backgrounds: towering soft cumulus clouds, luminous skies, sparkling water, fields of tiny flowers, drifting light particles. Cinematic lighting with glowing sunlight, light bloom, soft lens flare, and gentle atmospheric haze. Rich saturated color: warm golden and amber light, turquoise skies, deep teal seas, fiery orange glows, deep indigo night skies full of stars. Dramatic camera angles and shallow depth of field. Vertical 9:16, full-bleed artwork filling the whole canvas with no border, frame, or margin. No text, no subtitles, no speech bubbles, no watermark, no logo.

`visual_style` holds the same text without the "Vertical 9:16..." sentences.

### Jesus

Jesus appears in the cast and in prompts, always worded exactly like this:

> Jesus with long wavy brown hair, a full brown beard, and warm brown eyes, wearing a long plain off-white linen tunic with a deep terracotta red mantle draped diagonally over one shoulder and across his chest

Other rules:
- The crown of thorns appears only in Passion scenes.
- The rules for the baby or child Jesus and for the master in parables are the same as in paper relief.

### Color, camera and emotion

There is no fixed palette. A "COLOR AND LIGHT" paragraph asks for:
- turquoise or blue day skies with white cumulus clouds;
- gold, peach or pink dawn and dusk;
- indigo starry nights;
- a teal sea;
- white-gold holy light.

Other rules:
- Each scene asks for a different anime camera shot: an eye close-up, a low-angle hero shot, a wide shot, or a shot from behind.
- Each person on screen gets a named emotion.
- Group tunics use indigo, ochre, olive, rust, sand and sky-blue.

## What it applies to

On the Mac there is only one new story type, #22 "Christian gospel (anime)" in the Promesas project, for the Gospel of the day. It's a copy of #7 "Christian gospel (paper relief)" with only the image style changed. Everything else matches #7:
- the story prompt (hook, Scripture, teaching);
- the scene directions;
- voice C9fbwSpEaejywLWx722Z;
- 576x1024 images turned into 1080x1920 output;
- the render settings;
- the outro "Gospel app promo (App Store badge)".

The series and specialty types (#12, and #13 to #19) were not changed. They're still paper relief.

## Image model

nano-banana-2. It's set on each story, not on the story type.

## Built (on the Mac only)

- Story type row #22, created 2026-12-20.
- An entry added to the Mac's copy of `db/seeds/story_types.yml`.
- No commit was made.
- Test story #144 (Mac numbering) of Luke 1:5–25, from the same source as paper relief story #134. It has 26 scenes and runs 3:16.

## Proposed fixes (never approved or applied)

1. The look came out softer and more like a storybook than the reference. Push it toward sharper, higher-contrast TV anime, and require some close-ups and low angles.
2. Zechariah sometimes comes out young. The long style block probably pushes his cast description past the 1,500-character prompt limit, so shorten the style block.
3. Gabriel and Zechariah both got cream robes with sky-blue sashes. Give angels a look no one else wears.
4. Two images had Asian temple architecture. Add "first-century Judean architecture only, never Asian temples".

After the fixes, update the database row and the seeds file, then run a second test story.
