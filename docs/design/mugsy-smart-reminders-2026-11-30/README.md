---
document_type: historical
status: review-candidate
last_verified: 2026-11-30
---

# Mugsy smart-reminder creative review — November 30, 2026

This dated review records the authored second-edition message bank. See the
[current reminder contract](../../MUGSY_REMINDERS.md) for implementation,
production, pilot, and device status. This package is source and editorial
evidence; it does not establish deployment, delivery, or owner acceptance of
every message.

## Canonical bank

[supabase/functions/_shared/mugsy-copy-v2.json](../../../supabase/functions/_shared/mugsy-copy-v2.json)
contains **500 logging title/body pairs plus the eight existing reflection
messages**. The original v1 catalog is preserved. Reflection text, IDs,
requirements, destinations, and artwork remain unchanged; v2 adds novelty
metadata.

| Eligible family | Evergreen logging | Occasion overlays | Total logging |
| --- | ---: | ---: | ---: |
| First memory | 10 | 0 | 10 |
| Second memory | 20 | 0 | 20 |
| Return invitations and everyday drink memories | 250 | 70 | 320 |
| Home journal | 70 | 0 | 70 |
| Photo interest | 40 | 0 | 40 |
| Eligible repeats | 40 | 0 | 40 |
| **Total** | **430** | **70** | **500** |

Photo and repeat content is authored for the existing eligibility contracts;
its presence in the bank does not enable an unsupported opportunity. A person
can receive only the content for which reliable facts establish eligibility.
The total bank size is not a promise that every person has 500 eligible messages.

Ten sourced occasions each have seven complete messages. Date rules, regional
scope, source links, review date, and validity belong to the separate
[mugsy-occasions-v1.json](../../../supabase/functions/_shared/mugsy-occasions-v1.json)
calendar. Occasion copy remains a return invitation and cannot create an extra
sending slot or waive lifecycle eligibility. Conditional holiday language leaves
room for people who do not observe the occasion.

## Editorial direction

The title carries the smile. The body names a useful drink-memory action.
Mugsy is observant, welcoming, and a little mischievous. He does not shame people,
claim that they ignored him, invent a drink they consumed, or turn a journal into
a consumption goal. Tea, matcha, and other drinks belong alongside coffee.

Every title/body pair was authored as a complete message. This is not a Cartesian
product of interchangeable titles and bodies. Forty shared logging `angle` values
group genuinely related ideas across variants and, where appropriate, across
families. An angle is not a unique template ID in disguise. Themes provide a
broader editorial grouping. Calendar variants share coffee, chocolate, tea, or
other occasion concepts so similar dates do not look artificially novel.

A second editorial pass rewrote all 250 evergreen return pairs to replace
repeated page/moment/journal headlines with concrete observations and varied
Mugsy humor. In those headlines, `page` fell from 30 uses to zero, `moment` from
18 to two, `journal` from 17 to four, and `note` from 11 to five. These counts
show an editorial intervention, not proof that any variant improves retention.

| Angle | Example title | Example body |
| --- | --- | --- |
| Context around a drink | Some details miss the receipt | If a drink came with a view, a song, or a good conversation, keep the detail you liked. |
| Photo keepsake | Tiny paparazzi, excellent manners | A drink photo can be a keepsake. Add the part of the scene you want to remember. |
| Honest personal notes | The tasting notes can wear slippers | Your journal has room for a comfortable, personal description of a drink. |
| Useful future context | A useful note beats cup archaeology | If a drink has a detail you want to find again, keep the observation in your journal. |
| Gentle return | A wave, with no to-do list attached | Had a drink worth remembering? Pick up with the moment that feels right. |
| Personal pace | Mugsy is not holding a stopwatch | If a drink brings a moment you want to keep, start a memory at your own pace. |
| Home experiments | A tiny hard hat, a useful note | If a home make gave you an idea, keep what you changed and what you thought. |
| Proven repeat opportunity | The usual can have a new angle | Your next repeat memory can hold the look and feeling of this moment. |
| World Chocolate Day | A mocha plot twist | World Chocolate Day has Mugsy thinking in mocha. If you enjoy one, keep the moment in your journal. |
| International Coffee Day | An international day, a personal memory | International Coffee Day can hold a small story. Keep a coffee moment if you want to remember it. |

## Artwork

The bank uses all **18 existing approved pose/asset pairs** from the immutable
[Mugsy identity specification](../../brand/identity/mugsy-spec.json). Props support
the message: the camera accompanies photo prompts, the notebook accompanies
observations, cozy Mugsy accompanies pauses, and the builder accompanies Home
adjustments. There are no new identities, recolors, or holiday costumes in this
edition. Full artwork validation and routing support remain release gates in
the implementation contract.

## Verification recorded here

`python3 scripts/check-mugsy-copy-bank.py` passes for this candidate. It checks:

- 508 templates, including exactly 500 logging pairs and 70 occasion overlays;
- ten sourced calendar occasions and correct regional/date-rule shape;
- unique template IDs and normalized titles and bodies;
- title/body bounds of 64/160 characters, without accidental whitespace;
- approved pose/asset pairs and required lifecycle facts;
- bounded editorial safeguards against guilt, fake urgency, and consumption pressure;
- preservation of the eight original reflection messages.

The checker catches structural defects and specific prohibited wording. It is
not a substitute for editorial judgment, semantic novelty review, or real
retention evidence. Continuous renewal should produce another versioned,
reviewed bank; it should never feed unreviewed generated text straight into a
notification.

## Native Simulator review

The final native source at `3e34ad1` compiles as development 0.5.3 (27). Forty
focused native cases pass (16 XCTest methods and 24 Swift Testing cases).
The [capture manifest](capture.json) records original full-resolution Simulator
PNGs, hashes, fixture arguments and the result bundle. No image is generated,
cropped, composited or retouched. The safe launch disables real authentication,
backend data and analytics.

- [Full message bank](message-bank.png): 500 logging messages and eight retained
  reflections, with browsing and explicit preview controls.
- [Holiday selection](holiday-preview.png): October 28, US, seven matching
  Chocolate Day messages; the preview is explicitly separate from today's date.
- [Themed cards](chocolate-cards.png): complete approved cozy Mugsy art, inviting
  copy and local-preview actions.

These captures establish Simulator presentation and filtering, not APNs receipt
or owner acceptance on physical hardware. Local previews do not exercise the
remote Notification Service Extension or promised composer routing.
