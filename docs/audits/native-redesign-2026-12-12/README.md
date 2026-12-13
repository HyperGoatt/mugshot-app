---
document_type: historical
status: evidence
---

# Designing around a remembered sip

[Current product status](../../CURRENT_PRODUCT_STATUS.md) · [Surface coverage](COVERAGE.md)

This is a native presentation and privacy-copy review. The baseline is
`f0035792c1b9583df64b19284ba8a45698da12ea`. The comparison harness at
`a66d464` adds deterministic variations to the local fixtures. The phone
screenshots and test attachments stay outside the app bundle and repository.

## How to read the evidence

| Fixture | Conditions | Use |
| --- | --- | --- |
| Compact | iPhone SE (3rd generation), iOS 18.6, 375 × 667 pt | Short viewport, keyboard, text reflow, older native sheets |
| Large | iPhone 17 Pro Max, iOS 26.3.1, 440 × 956 pt | Full feed, navigation, large artwork, recovery |
| Tablet | iPad Pro 11-inch (M5), iOS 26.3.1 | Regular width, orientation and centered reading measure |

The standard comparison uses Light and the default Large text category.
Accessibility captures use the app’s accessibility5 and Reduce Motion overrides.
The app targets portrait on iPhone. The app shell selects light content, with
surface-specific exceptions including story and camera views.

Use the Debug MugshotTests scheme with a local-only configuration, loopback
Supabase endpoint, synthetic publishable key and empty PostHog token. Start
each independent journey with `--ui-testing --ui-testing-reset`. Reset only
the isolated fixture. Omit reset when testing relaunch. The app's existing
picker and search services can still hand off to OS services. Seeded places,
photos, visits, scores, guests and account labels do not establish signed-in
behavior.

## Recognition experiment

Use `--saved-audit-scenario=populated`, select Journal and hold the first
drink, place, date, audience and score constant. Repeat with
`--journal-without-photo` and `--journal-long-text`. Both designs were rendered
in SwiftUI on both phones before choosing. The production view contains only
the selected design.

| Question | A · Full-width photograph | B · Paired image and text |
| --- | --- | --- |
| Recognition | The photo is distinctive, but the 225 pt image pushes the drink under the compact dock. | The drink and cafe are readable together in the first view. |
| Missing photo | A large blank illustration field consumes the same height as a real photograph. | The same small space accommodates an approved Mugsy scene. |
| Long note | The title and note start late in the scroll. | The first prototype squeezed the note into the title column. A full-width note below the pair corrects that. |
| Actions | Opening and the next entry require more scrolling. | The audience, score and open action are visible together for the ordinary entry. |

Choose B. Date and audience introduce the entry. A regular serif drink name
anchors the place and photo. The note gets its own line length. At accessibility
sizes the image moves above the text. An additional
`--journal-missing-file` fixture checks the distinction between an absent
photo and one that could not be loaded.

## Capture and recovery

1. Open the local saved cafe and choose the missed-photo alternative.
   Enter Maple cortado and score the sip and cafe separately.
2. Add a caption. Select Everyone for the sip and raw note, narrow the sip
   to Private, then choose Friends. Verify the raw note stays Private and
   the public profile explanation is visible.
3. Use the deterministic first-save failure. Confirm the caption and selected
   audience survive without a receipt. Terminate the app and relaunch without
   resetting. Open Add and resume explicitly.
4. Retry, check the confirmed audience, finish and reopen the single entry
   from Journal. The local fixture does not test server idempotency.
5. Separately start another drink from a confirmed Cafe receipt. Two different
   drinks should appear once each at the same place.

**Protected recovery question.** The older
`testCafePulseKeepsTwoTruthsAndRestoresAddAnotherAfterRelaunch` fails on the
original compact build and the redesigned large build. Central Add starts a
new draft. The test expects a completed receipt to reopen automatically after
termination. In `SipComposerView`, the continuation call requires an explicit
draft but its completion branch requires the opposite. The published
completion restoration helper has no caller. Choosing an automatic handoff
would change draft resolution and recovery behavior. The redesign leaves
this path and the failing expectation intact. Explicit recovery of an
unfinished save and the immediate second sip have separate tests.

## Local test contracts

The pre-redesign binary and the first redesigned binary both passed the
16 XCTest cases and failed the same four assertions among 592 Swift Testing
cases. The following tests now assert the documented values. Production
logic is unchanged. All 608 passed in the local rerun.

| Expectation | Authority |
| --- | --- |
| Actuals belongs to Make before Capture, which is step 2 | Home Sip V3 at `abac2c7` and the September 18 changelog. The round trip must still restore the exact phase and recipe decision. |
| The two profile share paths use “Add me on Mugshot · @username” | [Native link preview contract](../../REPAIR_SHARING_STATUS.md), implemented in `ee390fd`. The separate message and private-field exclusions remain tested. |
| A personal pin reports the completed Mugshot average | September 14 changelog and `62991fa`. Keep the exact numeric average. Check the personal audience, source and label separately from the Friends fallback. |

The criteria journey resumes the named seeded draft through the existing
explicit picker. It asserts the current Flavor balance identifier, all 17
contextual drink ideas and 21 cafe ideas. The earlier test assumed automatic
resume and an older suggestion catalog. It also checks target sizes before
using the menu, pin and confirmed removal.

## Feed, photos and edits

The same author and drink layout serves both Feed variants and opened sips.
There is no text over the image except the position indicator. One measured
cover sets the pager height. A 2:3 photo initially produced a 496.5 pt
accessibility target in a 441.5 pt crop on SE. Constraining the image to the
page fixes that overlap. The 3:2 fixture uses the original wide frame.
Full screen keeps the complete photo. Neither fixture performs an upload.

The score is a static number with the scale as its accessibility value. The
collapsed journal note uses a short excerpt that can wrap. The complete note
and its audience appear on expansion. The test checks hit region, sufficient
description, clipping and traits on the wide photograph. On both phones the
long title now ends above the cafe button at accessibility5.

The editor and composer share the same audience explanation. In the local
editor, narrowing from Friends to Private also narrowed the journal note.
Widening the post to Everyone left the note private. A simulated edit failure
kept the caption and both toolbar actions in view. The comment test typed
locally, scrolled and checked that only one composer retained the text.
Remote recipients, external shares and server-side changes were not exercised.

## Boundaries

The review preserves service, schema, ownership, retry, account, analytics and
release contracts. No linked backend writes, hardware acceptance, archive,
distribution, version bump or deployment are part of this evidence. The
previous TestFlight hold and other branches' acceptance conditions remain.
