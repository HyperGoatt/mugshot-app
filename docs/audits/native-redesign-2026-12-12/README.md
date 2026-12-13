---
document_type: historical
status: evidence
---

# Designing around a remembered sip

[Current product status](../../CURRENT_PRODUCT_STATUS.md) · [Surface coverage](COVERAGE.md)

This is a native presentation and privacy-copy review. The baseline is
`f0035792c1b9583df64b19284ba8a45698da12ea`. The comparison harness at
`a66d464` adds deterministic variations to the local fixtures. The Simulator
screenshots and test attachments stay outside the app bundle and repository.

## Review path

- Start with the [two Journal layouts](#recognition-experiment). Follow
  [Maple cortado](#capture-and-recovery) from a saved cafe to one confirmed
  entry, then compare a [three-photo draft](#restoring-photos-through-two-interruptions)
  and a [missing or inaccessible image](#feed-photos-and-edits).
- Check [Map and Saved](#map-saved-and-cafe-lists), the
  [first launch](#first-launch-and-account-entry), [Settings](#settings-reminders-and-safety),
  [Home](#home-and-recipes) and [system entry points](#widgets-and-place-import).
  The [coverage table](COVERAGE.md) includes every reviewed family.
- Three existing service decisions affect privacy. An [additional cafe sip](#additional-cafe-sip-audience)
  can inherit a public visit, [editing a list](#saved-list-visibility)
  can replace the chosen audience and [attaching a recipe](#two-recipe-audiences)
  can widen access to the original version. The interface explains these
  consequences. Changing the underlying rules requires separate approval.
- The [verification record](#verification-record) distinguishes native app
  results from isolated tests, source review and unverified environments.

## How to read the evidence

| Fixture | Conditions | Use |
| --- | --- | --- |
| Compact | iPhone SE (3rd generation), iOS 18.6, 375 × 667 pt | Short viewport, keyboard, text reflow, older native sheets |
| Large | iPhone 17 Pro Max, iOS 26.3.1, 440 × 956 pt | Full feed, navigation, large artwork, recovery |
| Tablet | iPad Pro 11-inch (M5), iOS 26.3.1 | Regular width, orientation and centered reading measure |

The standard comparison uses Light and the default Large text category.
Accessibility captures use the app’s accessibility5 or Reduce Motion override
where indicated. Selected SE runs changed the system text category too,
including the Map permission return, alert and ratings sheet.
The app targets portrait on iPhone. The app shell selects light content, with
surface-specific exceptions including story and camera views.

With the system set to Dark, the iPad kept the active Journal tab and
the typed Cardamom latte, including its missed-photo choice, through both
landscape orientations, inverted portrait and return to portrait. The full
Weekly Pour journey exercised the dark standout and light export preview.
On SE, the system Dark run covered contrast, safety and a reduced-motion
cover. These checks respect the app’s existing color scheme choices.

Use the Debug MugshotTests scheme with a local-only configuration, loopback
Supabase endpoint, synthetic publishable key and empty PostHog token. Start
each independent journey with `--ui-testing --ui-testing-reset`. Reset only
the isolated fixture. Omit reset when testing relaunch. The app's existing
picker and search services can still hand off to OS services. Seeded places,
photos, visits, scores, guests and account labels do not establish signed-in
behavior.

The unseeded launch check also ran without UI testing flags. Both
phones opened in Light and Dark. On iPad both appearances opened in
portrait and landscape. The first iPad attachment captured an incomplete
landscape window, so the launch test now records the entire display.
The eight configurations are Xcode launch arguments within three test
cases. This covers local entry, not the restoration of a real session.

### Reconciling the source with the journeys

The coverage table groups related screens, shared views, extensions and
inactive paths into 100 rows. A SwiftSyntax pass covered all 257 Swift files
in the four shipping source directories and the 253 Swift files in those
directories at the baseline. It included conditional compilation branches.
A declaration count is not a count of reachable screens.

| Source check | Baseline | Candidate | What was checked |
| --- | ---: | ---: | --- |
| Direct interface declarations | 623 | 658 | 102 current files, including 558 SwiftUI views plus modifiers, shapes, controllers, styles and extension entry points |
| Selected presentation, routing and host calls | 447 | 465 | Each of the three decreases traced to an equivalent destination or handoff |
| Explicit accessibility identifier calls | 237 | 285 | Eight previous call expressions changed shape, moved or shared an existing value |
| Discovery and Roadmap flag references | 31 | 31 | Same group, member, owner and count. Defaults and rollout remain separate. |

The review also located 22 system integration declarations and 99 launch
environment references. The [system router](../../../testMugshot/Services/SipSystemRouter.swift)
contains six intents. Cafe, Home, Repeat, Brew and Journal have App Shortcut
phrases. Camera is a separate intent. URL routing and the installed widget
were exercised. Siri and the OS Shortcuts catalog were reviewed in source.

- The small widget now owns its Cafe URL. The other widget family retains
  independent links. The Home make chooser uses a confirmation dialog after
  a menu would not open on iOS 18. Private makes enter the existing Home
  destination by ID after a nested destination returned to Journal.
- The edit error identifier moves through the shared error view. Journal
  passes the cafe identifier to its new memory row. Home passes its Make
  again identifier to the chooser. The screen header computes its default
  identifier and keeps the former Make and Publish Mugshot values.
  The session and reminder notices select the previous identifiers by kind.
  The missed-photo action and comfortable Saved card each replaced two
  branches with one shared control.
- The source index links declarations to the relevant coverage rows for
  their file. A call can be reused across destinations, hidden by an
  account gate or inactive in Release. Simulator evidence is attached
  only to the states actually exercised.

## Recognition experiment

Use `--saved-audit-scenario=populated`, select Journal and hold the first
drink, place, date, audience and score constant. Repeat with
`--journal-without-photo` and `--journal-long-text`. Both designs were rendered
in SwiftUI on both phones before choosing. The production view contains only
the selected design.

> **Measurement correction** · The original comparison incorrectly gave both
> images in A the same height. The prototype used 225 pt with a photo and
> 132 pt without one. In the no-photo capture on iPhone SE, the Open label
> started at 608 pt in A and 502 pt in B. The tab buttons started at 582 pt.
> The choice of B stands.

| Question | A · Full-width photograph | B · Paired image and text |
| --- | --- | --- |
| Recognition | The photo is distinctive, but the 225 pt image pushes the drink under the compact dock. | The drink and cafe are readable together in the first view. |
| Missing photo | The Mugsy illustration takes 132 pt. Open still falls behind the dock on the SE. | The same 118 × 140 pt space holds either a photo or an approved Mugsy scene. |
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

The baseline and final comparison hold both ratings at 3.0. On Pro Max
an intermediate automated tap exactly between the two halves of a star
selected 2.5 for the sip and 3.0 for the cafe, producing 2.8 in Journal.
The test now taps 11 pt to either side of the third star’s center,
verifies 2.5 and 3.0 for each control and checks 3.0 after retry in
Journal. Both phones and iPad passed. The score calculation did not change.

### Restoring photos through two interruptions

Run the Cafe photo and cover test in a fresh fixture. Only the first
launch supplies three photographs. Choose the second as cover, enter
Chai cortado, choose Private and inject an authentication interruption.
The warning appears without a receipt. Relaunch without any photo seed,
verify a blank Add, then explicitly resume. The caption, three photos,
cover and Private audience return. Select Friends, force a failed save and
relaunch again. The raw note stays Private. Retry names Friends. Only the
successful local retry shows a receipt.

Both phones and iPad showed one Journal entry. Visual comparison of the
second thumbnail, the two review screens, Journal and the first of three
photos in detail showed the same table by the window. This is fixture
evidence for the UI and persisted local draft. No session credentials were
changed and no remote photo upload was attempted.

### Elsewhere and the review heading

Elsewhere needs a name for the setting. Its exact coordinates and a
setting score are optional. The compact fixture first tries a drink
without a setting. After typing Train window, Apricot iced tea can
advance. The sip still needs its own rating and a caption. Both
audiences start Private. The receipt for that example said “In your
Home journal” because it shared an action title with Home. The new
check reproduced the incorrect receipt and now requires “In your
Journal”. It opens the single saved sip, checks the setting and verifies
that the name does not link to a cafe.

A review heading that said Publish above Save · Private also suggested
a public outcome. Review Mugshot is now the visible heading for every
context. The existing identifier for the non-Home heading stays in place.
The other 26 screen header call sites keep the generated identifier.
In the confirmed private fixture the remaining work says “Saved
privately” and the form stays disabled until the operation finishes.

### Audience, notes and first-save consent

A draft can contain a sip note and a cafe or setting note. The Review
screen showed one Raw note choice without identifying the notes it
covered. The Settings text also implied notes could never be shared.
On all three devices a local Cafe draft with both notes switched to
Friends. The updated explanation named both fields and the save action
repeated the note audience. Narrowing the sip to Private then choosing
Friends again left both notes Private. No save was needed to check the
controls. Private Home make notes are separate from this choice.

The original first-save sheet used Got it · Publish for all three
audiences. It mentioned an existing opt-out below the general sharing
rules. The updated notice puts that choice beside the intended audience,
names the action, explains public reach and independent profile settings,
and retains the older-post disclosure. Back leaves the selected audience intact. While
an acknowledgement is in progress, Close dismisses the sheet and
explains that the request continues. An error leaves the action
available again. No change to the policy lookup, account check,
acknowledgement arguments or save callback was needed.

All four notice fixtures ran on the SE, Pro Max and iPad. At first the
Everyone test could match the background selector through the sheet.
A dedicated identifier now verifies the sheet text. Accessibility 5
also exposed a test limitation. The last 86 pt of the iPad action were
below the form even though XCTest reported a usable target. The check
now scrolls until the whole row fits between the navigation bar and the
bottom of the form. The first failure simulation also left most of Retry
outside the SE viewport. The test scrolls again after the error.

The separate text-only Everyone confirmation remains in source. Its
policy requires zero visuals. This composer requires a photo or an
explicit missed-photo choice before submission and counts the latter as
a visual. The ordinary route cannot exercise that prompt. The tests do
not bypass validation or contact a profile service to reach it.

### Review, tagging and recipe permissions

Four overlapping initials covered part of the tag action. The People
picker could show a search failure and “No matches” together. Review
now places the count and plus button above the initials. The picker gives
a person room for a display name, username and selection state. It keeps
the last result with its query. Cancellation, an empty successful search
and a failed request have different outcomes. The delay, blocked and
self filters, limit of 12 and Done callback are unchanged. Cancel leaves
the original selection intact. The tests use a local user with no real
search or tagging request.

Review has two separate decisions for a recipe. The system menu
abbreviated the selected source. A long toggle looked tappable on
the SE while most of the sentence and the switch were below the fixed
action. Use a wrapping source label, keep the native choices and switch
and place the explanation beside the permission. Moving from original
to purchased disables Everyone. The sip can stay Friends while the
instructions stay Private. Tests check the audience on the save action
without publishing or granting access. They scroll the control above the
footer before tapping. The original menu and the new one both use the
existing source and audience bindings.

### Editing from Review

On the phones the score sheet opened halfway. The 42 pt Add my own
button came after 15 suggestions for this drink. Making the button
easier to reach exposed a second issue. Its alert belonged to Review.
Tapping it closed the editor, so Cancel left the member in Review.
The score sheet now starts tall, still offers both heights and owns the
alert. Add my own sits beside the count or below it at larger sizes.
The suggestion rail, custom entry, pin, importance and rating controls
keep their original identifiers and bindings.

In the local Maple cortado example, cancel an entry, start again and
add a sip criterion. Close the sheet with Done and reopen it. Both the
new criterion and the original sip and cafe criteria remain. The early
fixture hard-coded an overall score of 3 even with one criterion rated
4. The final preview uses the existing score calculation. This change
is confined to sample data.

A tap near the upper right edge of the drink field also missed. The
six uses of the labeled field now include the inset inside the visible
border. The details sheet starts tall at accessibility sizes. A change
of cafe waits for sheet dismissal instead of a fixed delay. Tests type
in the focused field, compare the value after reopening and return from
a cancelled cafe choice with the original drink, caption and audience.

A passing result initially obscured a problem. During slow scrolling
on iOS 18, XCTest dismissed 12 unexpected prompts on the SE. Ten
were Rename and two were Add. A drag that ended inside a tall button
could activate it. The test now checks for an unexpected alert after
each drag. The SE reproduced the failure. On iOS 18 these two buttons
recognize a tap and expose the same button to assistive technology.
The first version blocked a long scroll on iOS 26. Those devices keep
the native plain button. Both phones and iPad now reach the cafe
criterion at the largest size. A deliberate Add, Cancel and a separate
Rename of Maple finish still work. The three runs logged no automatic
dismissal of a prompt.

On a later run one full upward swipe carried the Body pin past the
fixed header on the SE. A second swipe moved away from the target.
The test now positions the pin and the cafe importance control with
short drags in either direction. It checks for unwanted prompts and
still changes the scores, unpins Body and confirms removal. The
recording distinguished this overshoot from the spurious prompts.

### Additional cafe sip audience

A signed-in member can choose **Pour another one**, switch the added sip
to Private and still have its drink and caption reach Everyone. The first
sip set the cafe visit audience. This is a pre-existing service rule. The
follow-up selector still limits how broadly the raw notes can be shared
and the app remembers the choice for future cafe sips.

1. `SipComposerView.addAnotherSipToCompletedSession` starts
   `SipDraft.additionalSip`. The pending record retains the link to the
   session and the secondary role.
2. `SipPostPublicationSetupWorker.finish` passes visibility when publishing
   a primary sip. Its secondary path calls `CafeSessionService.appendSip`
   without an audience.
3. In `20260717142724_add_cafe_sessions_and_pulse.sql`, the append function
   at lines 1751 and 1826–1832 assigns the visit's current visibility.
   The initial save can be Private while setup is pending. A matching
   Private result at that point cannot promise the sip will stay Private.
4. Read-only catalog hashes matched the repository bodies of
   `get_cafe_sessions_capability_v1`, `ensure_cafe_session_v1`,
   `attach_visit_to_cafe_session_v1`, `finalize_cafe_session_sip_v1`,
   `publish_cafe_session_v1` and `append_cafe_session_sip_v1`. This compared
   definitions only. No member records were read, no publication function
   ran and no live outcome was tested.

The original preview showed a Private action for a visit previously set
to Everyone. The revised review and first-save notice identify the visit,
warn that its audience applies and suggest starting a separate sip for a
different audience. A previous choice is shown only for the same account,
visit and cafe with an identified primary sip. An incomplete retry reference
shows the unknown-audience warning. The ordinary local follow-up keeps its
own audience choice.

The receipt uses the already available visit when the visit and owner IDs
match. It identifies a difference between the choice and the last returned
audience. With no match it names the choice as unconfirmed. An added cafe
sip keeps the visit warning even when both values agree. The artwork
preview repeats the warning, as does the external confirmation when
the existing flow presents it. Link requests and confirmation still
use the original selection. The existing Everyone path can proceed
without a second confirmation. No read, link permission, share
payload or projection changed. The local tests used synthetic receipts,
including one with a wider audience, and opened the artwork without sharing.

**Open privacy decision.** Require explicit agreement to the visit audience,
allow separate sip visibility, or retain the existing rule. Changing this
requires product and service review, including older visits, retry,
projections and link eligibility. A warning alone cannot enforce a narrower
audience. Verify signed-in behavior before expanding distribution.

### Partial recovery

The generic fallback for a failed, unconfirmed operation used to say
the sip had been saved. The coordinator and setup worker have copy-only
changes. The banner and details distinguish a server save from remaining
setup and cleanup on the device. They cannot infer that an audience is
already active. Local failures, offline states, a verified save with
cleanup pending, and the queue summary were tested without publishing.

The recovery coordinator reports whether *any* save was confirmed.
A summary of two interrupted saves previously offered Finish even when
one sip had a missing photo or had yet to be checked. The shell now
counts the saves needing attention and reserves Finish for a complete
set of confirmed issues. Review separates each visit, shows the reason
and identifies any outstanding check. The callback and the coordinator's
eligibility rules stay unchanged.

All three targeted regressions reproduced on the large phone and iPad.
The corrected private confirmation, mixed result, partial result and
Elsewhere journey passed on both phones and iPad. The first three use
controlled presentation states. The fourth saves locally through the
normal composer. None exercises a remote write.

### Relaunch and interrupted confirmation

The former
`testCafePulseKeepsTwoTruthsAndRestoresAddAnotherAfterRelaunch` failed
on the original compact build and the redesigned large build. It expected
a confirmed receipt to replace central Add after relaunch. That expectation
came from the July change at `d268920`. The later fix for IOS-007 at
`10db159` removed automatic restoration from central Add. The [current
product rule](../../CURRENT_PRODUCT_STATUS.md) and [IOS-007
record](../../CURRENT_SPRINT.md) require an explicit choice.

Two replacement checks exercised the original app binary and the redesign.
Neither changes recovery, writes, persistence or the completion lifecycle.

- `testCentralAddStartsFreshAfterRelaunchFromAConfirmedCafeSip` checks a
  blank Add after quitting before Done. The stored completion copy can
  appear in Drafts alongside the confirmed sip. Counting names alone
  found two labels. Counting the cafe destination showed one confirmed
  visit. Explicitly resuming the copy can still offer Save. A deliberate
  second **local** save used the same visit ID. After Done, the Journal
  showed one saved visit and no draft for that sip.
- `testCafeFollowUpResumesExplicitlyAfterRelaunch` chooses Pour another
  one first, then quits during the second drink. Resume draft restores
  the second caption and Private audience. After saving, each of the
  two drinks appears once, both linked to the same cafe.

The first check was extended after the original run to require “Also in
Journal” on the matching draft. Before the label, the iPad reported zero
matches. Both phones and iPad now report one before Done and zero after.
The label uses only the active owner's loaded entries and exact visit ID.
Three focused tests include same-name drinks, missing or switched owners,
a foreign row and a signed-in account with only a local match. No service
lookup, automatic receipt handoff or new submission is involved. Whether
to treat a confirmed copy differently in Resume draft is a separate product
decision. Remote re-submission was not attempted.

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

The smaller Journal photo had a similar issue. On the previous build
the accessible image was 130 pt wide in a 116 pt crop on both phones
and 184 pt wide in a 164 pt crop on iPad. It extended past each side
by 7 pt on iPhone and 10 pt on iPad. A missing file could
produce a second warning symbol in the tree. Both the local and remote
photo views now give the visible crop one accessible image. Loading and
failure have a single label, including inside a 72 pt icon-only fallback.
A remote view with no image or identifier says “No photo.” The larger
photo-free memory layout still gives priority to the drink and note.

A separate test host reused the production photo views, protected loader
and image store with synthetic viewer identities, local responses and
the bundled latte image. Tests on the three Simulators covered four cases.

- An empty view, a delayed response and a loaded photo have distinct labels.
  Denial and a failed download both say “Photo unavailable.” The accessibility
  tree revealed neither the cause nor a path.
- Switching accounts with the same image key did not reveal the cached
  image to the second account. A new authorization could show it. Clearing
  the store and announcing a safety change removed the image.
- A late response from a replaced request did not restore its pixels.
  The local path test also replaced an unfinished load with a missing file.
- The 288 × 246 pt and 72 × 72 pt samples passed text clipping and contrast
  checks for the failure state at maximum text size.

These tests exercise presentation and reuse. They do not establish a
real account’s access, storage policies or remote availability. The
Journal test checks the crop and the missing-file label in the actual app.

The score is a static number with the scale as its accessibility value. The
collapsed journal note uses a short excerpt that can wrap. The complete note
and its audience appear on expansion. The test checks hit region, sufficient
description, clipping and traits on the wide photograph. On both phones the
long title now ends above the cafe button at accessibility5.

The post editor and composer share the same audience explanation. In the
post fixture, narrowing from Friends to Private also narrowed the journal
note. Widening the post to Everyone left the note private. The comment
test typed locally, scrolled and checked that only one composer retained
the text.

A separate edit form changes a local visit through DataManager. On a
Flat white with no caption it showed a count of zero and a disabled Save
without an explanation. That form now explains the local scope, caption
requirement and private journal field. Cancelling a typed caption and a
move to Private restored Friends and the blank caption. Saving “Coffee
before the ferry” and “Remember the corner table” kept the two fields
distinct on reopening. A structured note stays read-only.

An isolated test held each form's existing save callback open. A double
tap yielded one pending response. A failed response kept the changed
caption and reopened Save. A second double tap yielded one new response.
Both tests passed on the SE, Pro Max and iPad. This checks the controls
during a failure that the synchronous local update would not ordinarily
return. Remote recipients, external shares and server writes were not
exercised.

The first maximum-size check missed a sheet that did not inherit the
Debug size setting. It now measures the actual three-line field and
requires more than 120 pt. The standard field was 61–65 pt. On iPad a
recording showed the test tapping Journal through a partially visible
Open sip button. The new check exposes the whole button above the dock
and scrolls through the form to the full Save action on each device.

On the SE the first caption field cleared the keyboard text but its
bottom border extended 18.5 pt below the top of Done. The updated check
includes the 14 pt inset around each local field and the posted caption.
The first correction cleared Done by 5.5 pt, but the SE regression
run later found an 11.5 pt overlap. The local device explanation now
shares the drink header. The caption and note keep a 44 pt bottom
reservation. Both fields cleared Done by 25.5 pt in the rerun, including
the 14 pt field inset. The two forms share the field style. The existing values and limits still
govern Save. A message that exceeds the available error area opens in
full from Save issue.

## Map, Saved and cafe lists

The app keeps the map mounted. A result panel uses 36 percent of the
available height while focused and up to 55 percent when browsing. Selecting
a pin with coordinates on a compact phone starts at the existing 258 pt
detent at standard sizes. More details, a swipe, and Close keep their
original destination. On iPad the search panel is bounded to 484 pt.
The camera, zoom thresholds, scores and ranking inputs are unchanged.

### Location permission and large text

Declining the Simulator’s system permission prompt exposed an overlap.
On SE at maximum text size, Settings extended to 449 pt while the
ratings key began at 273 pt. The button was still reported as tappable.
At standard size a second attempt to center on the user moved that
control about 36 pt while showing the fallback guidance.

Search, the location notice, recenter and the rating key now share the
available height. When space runs out, Ratings opens the same thresholds
and pin explanation in a scrolling sheet. At maximum text size the map
can show a compact Location off row and a Settings gear. Trying to center
again puts search guidance next to the stationary button. The app can
still use manual search while location is denied.

The seeded For You test combines denial with a failed loopback read.
A first revision clipped Retry and part of Castro Coffee on SE. Now the
recommendation and See all picks sit above the actual dock inset. The
camera still extends to the edge. An accessible Issue button opens
the complete error at large text sizes. The test opens it, closes it,
tries again and reaches the full place list. An offline retry does not
establish successful service recovery.

On SE the first recent result previously started 2.5 pt below the
visible results panel with the keyboard open. Removing the extra
subtitle and dropping the decorative clock at accessibility sizes put
the cafe name and the first tap inside the panel. The address can scroll.
A tap opened the matching cafe sheet and dismissed the keyboard. The
permission tests reset only the test app’s location decision on the
throwaway Simulator. No location access was granted.

### Scope and Saved actions

The scope menu on iOS 26.3.1 logged a UIKit warning about placing
`_UIReparentingView` inside the hosting view. It was present on the
original iPad build. A native picker stopped the warning in an isolated
comparison, but taps 21 pt below the center missed on both phones. Four
picker variants had the same problem. The existing SwiftUI Menu responded
at that point, including when returning from the recommendation list.
The test checks the Visited and For You labels as well as the visible
results after Favorites and All. The framework warning remains open.

Two rapid removals exposed a presentation bug. The first Undo timer was
cancelled when the second took over. Its removed cafe stayed visible in
Favorites even after undoing the second removal. Retiring that temporary row
with its timer fixes the duplicate state. The test confirms the result after
a relaunch. Cafe state mutations, ordering, request generations and local
rollback are unchanged.

Use the populated Saved fixture and the existing detail-loading,
detail-error, offline-cached and save-failure scenarios. Check the known
personal score of 4.8 during loading and failure. The Save note target
increased from 14.5 pt to 48 pt. Its status stays above the bottom edge and
dismisses independently of the sheet. The local test opens the note again
and checks Want to Try.

The list-control fixture includes an editor invitation, a failed refresh,
membership, a public cafe and an invited-only list. The map-control fixture
isolates a Friends preview and a cluster. These are production views with
local models. The invitation and list callbacks are inert. The map fixtures
confirm selection with a local label. Friend Close measured 9.5 pt before
and 48 pt after. Scrolling to a friend, tapping the action, dragging the
header up 110 pt and closing were checked separately. A swipe confined to a
16 pt label did not cross the 50 pt gesture threshold.

A separate test host presented the actual list editor with a suspended
local response. It changed neither a list nor a role on the service.
The existing name and note limits are 80 and 280. Both phones accepted
those lengths, disabled Save at 81 and 281, then allowed it again after
one deletion. On SE a 281-character note scrolled the reason below the
keyboard action. The reason now precedes the field. The longest test
name, 80 uppercase W characters, still left 9 pt below the note.
The original name field clipped “Saturday market” at the largest size.
A first wrapping version turned Return into a newline, including when a
word was selected. Return now closes the keyboard and keeps the name.

A pending create or edit locks the submitted fields. The failure test
preserves them, enables a deliberate retry and checks one more local
response. Ownership transfer keeps the required confirmation and limits
the choices to accepted members with a user ID. A long failure can open
in full from Transfer issue. Cancel dismissed confirmation without a
request. The local callbacks do not verify permissions.

Public creation first creates a private list, then asks for publication.
A failed response can follow an earlier successful step. The message
asks the owner to check Saved for a private copy. Detecting that outcome
or guaranteeing idempotency would require a separate service decision.
The fixture checks for a warning and the absence of confirmation. It
cannot establish which server step failed.

### Choosing a cafe

The cafe picker exposed the sheet identifier on its search field.
Near me measured 14.5 pt. Padding the field looked sufficient but a tap
21 pt above the center failed to focus on Map. A shared input region
now includes the magnifying glass and the space around the native field.
Clear has a separate target. At larger sizes the location action has
its own line. While typing at accessibility sizes the redundant search
instruction steps aside for the results. The location action remains.

Use the recent-place fixture and the simulated search error. Type
Maple, check Try again and the typed-name alternative, clear it and
cancel. The selection, seeded photo and entered drink are independent
of the search. The picker owns focus. Its original dismissal still
cancels active searches. The edge test visits Map first and then the
composer. Each field must be measured inside its own search area because
Map can remain in the accessibility tree. A separate check retries the
failed query, chooses Maple as typed and checks the same photo after
dismissal. The first compact test drag hit the keyboard suggestions,
as the recording showed. The test now starts above the keyboard.
Local search and a simulated failure do not establish the provider
response or the device position.

### Saved list visibility

A description used to replace the audience in list detail. A suspended
test exercised Save on a list with a note. Selecting Friends and
returning Private left only the note visible. The detail now keeps both,
flags the discrepancy and allows the owner to dismiss just that notice.
A matching response produces no warning. Cancelling after a change keeps
the previous selection. An error can follow a completed first step, so
the editor asks the owner to check the saved list before trying again.
Another test held an older detail read until after Save. The old response
used to replace Private with Invited only. The view now retires the
older read when it receives a confirmed change.

The underlying publication issue predates the redesign. The update in
[CollaborativeCafeListService](../../../testMugshot/Services/Supabase/CollaborativeCafeListService.swift)
submits the selected nonpublic audience to the
[update function](../../../supabase/migrations/20260722034500_alpha_collaborative_cafe_lists.sql).
It then calls
[setPublication](../../../testMugshot/Services/Supabase/PublicCafeListService.swift)
even for Friends and Invited only. In the
[publication function](../../../supabase/migrations/20260806203723_discovery_v1.sql)
the false branch writes Private on an owner’s nonsystem list and revokes
active public links. The true branch can create a link and requests
comments enabled. Creating a nonpublic list skips this second call.
[Invitation visibility](../../../supabase/migrations/20260913042453_sprint1_private_collaboration_screening_exclusion.sql)
distinguishes pending membership from access to the cafes. A Private
list can still have accepted collaborators.

A read-only catalog query compared hashes of the function bodies for
`create_cafe_list_v2`, `update_cafe_list_v2`, `set_cafe_list_publication_v1`
and `can_view_cafe_list_items_as` with the latest definitions above. All
four matched. The query read no user records and invoked no account
operation. This establishes definition parity only. The UI uses the
actual response and makes no compensating request. Correcting this
requires separate approval of the service behavior, including what
happens to links and comments, plus disposable contract tests. No
migration, permission or remote record changed.

### Pending work and partial results

A failed friends lookup had said everyone was invited. The picker now
separates failure, prior membership, a search miss and an available
invitee. An error adding a cafe appeared behind its sheet. The same
error is now available above the options. The lookup host replaces
friend, location, place and list services with local results. Search
failure is distinct from a completed search with no results. Existing
members are excluded and the default is still Can view.

The original role control did not provide a full 44 pt target. During
revision, dragging within a long name in a scrolling stack could send
a simulated invitation. The picker now uses a native list. Role choices
use 48 pt rows and 12 pt horizontal insets. A first version reduced
the top margin and triggered a clipping diagnostic on iOS 18.6. Each
phone and the iPad passed the revised check at standard and maximum text.
The tests tap Can edit 21 pt below center, check that only one role is
selected and drag three times inside the wrapped name. Scrolling sends
nothing. A separate tap sends one invitation with the selected role.
Failure retains the role for a deliberate retry.

A simulated summary named two cafes, omitted the items and suggested
adding the first cafe. A public summary with one cafe and a failed
read also said the list was empty. A detail read can have three different
outcomes. A populated response shows the places. An explicit empty array
with a count of zero shows the Mugsy empty state. Missing details keep
the summary and show an availability message. An invitation without
item access shows the existing privacy explanation. A failed read
after a successful addition cannot restore the old empty prompt. The
same distinction applies to missing member details.

The audience and transfer checks use a short viewport. On the SE, reading
a long explanation could move the menu above the screen. The invitation
warning or transfer error can also move the selected member below it.
The test scrolls back and verifies the selection and enabled state before
using the next action. It also checks that pending transfer does not move
the name, Done remains disabled during the request and the complete error
can be opened and dismissed.

A double tap while inviting a friend produced one held request. Done
still closes the sheet. Initially, reopening it would have permitted a
second request and the first failure was lost. The detail now keeps
the pending state and displays the result after dismissal. A successful
addition followed by a failed read names the cafe that was added. Reload
uses the existing list read.

A pending public comment initially allowed more text. On success that
text disappeared. The field now locks while the submitted comment is
pending and stays editable after failure. An edge tap below its visible
text originally missed on both phones. The input now uses the whole
form field. Reload was 16 pt high on the SE. It now accepts a tap
21 pt from its center. When the server has confirmed a comment or a
deletion, a subsequent read failure explains which step finished.
A stale copy of a confirmed deletion stays out of the conversation.
The test repeats the read, checks the remaining comments and confirms
no second mutation. Failed deletions retain the comment and permit a
deliberate retry.

Three deliberately held reads exposed a different issue. The earlier
summary could undo a confirmed Follow. If the read finished during the
request, toggling the returned flag could also reverse the requested
choice. A read that finished after a successful comment refresh could
erase the new comment. The detail now assigns the confirmed requested
value, accepts missing cafes from the earlier read and only uses the most
recent comment response. The fixture checks both orders and one visible
copy of the comment. A header that read “4 followers · 1 cafes” now uses
the same count wording as other cafe labels. Spoken counts for a single
comment, like and reaction are also singular.

Six more delayed-response checks reproduced missing feedback. Loading
details could clear a failed Follow, hide the reason a comment failed
or replace the action error with a timeout. A failed read could remove
a confirmed Follow message. Finishing Follow could also remove Reload
while details were missing. A guest tapping Follow during an outage
could get no sign-in prompt. The view keeps read and action feedback
separate. A successful Reload clears only the action warning present
when it started. The test uses two failures with identical wording to
check that a newer warning survives. These changes do not initiate
a request or repeat a write.

A separate local public list host held follow, copy, Want to Try, report
and deletion responses. It distinguished a guest prompt from confirmation,
a pending cafe save from Saved, owner deletion from reporting another
author and a closed discussion from a blank composer. The pre-existing
public item rule also disables Directions on a saved row. Opening the
cafe remains available. Changing action eligibility is outside this
presentation pass.

The signed-in loaders, friend membership,
real directions and list mutations are outside this evidence. Source review
covered role changes, acceptance, transfer and deletion guards. Authenticated
For You saves retain the existing optimistic local state and separate remote
error path. No retry or rollback contract was changed.

## First launch and account entry

The baseline used eight steps with a nine-step count and image-sized hotspots.
The final two pages read 8 and 9. The signup purpose and privacy language were
part of the image. Live text now shares the step enumeration with navigation,
uses existing photography and approved poses, and wraps alongside real actions.
The optional signed-in goal tour is a separate Debug preview. Its QA flag
kept the introductory cover presented after starting the tour. On iPad the
portrait reference then laid out Next below the display. One presentation now
holds three goal screens and five tour stops. The existing analytics step
numbers and total are unchanged.

The short phone previously used nearly its full height before the email field.
Forgot password and Resend were about 16 pt high. Cancel and sign out was 17 pt.
The avatar was clipped at the bottom of its banner. Now identity fields precede
optional media, the banner clips only its own image and the keyboard has a clear
exit. Guest merge describes the account change because
`AppAuthModel.mergeGuestSaved` adopts Home data locally before cafe sync.
The two saved groups can overlap. The confirmation count is the number of
distinct cafes. The fixture inspects the choices without invoking a merge.

Reproduce entry states with `--ui-testing-entry=` and one of `signIn`,
`register`, `loading`, `configuration`, `unavailable`, `password`, `profile`,
`guest` or `merge`. The keyboard checks use example.invalid and mismatched
dummy passwords. No provider request, recovery mail or profile submission is
part of these tests. The first-launch and signed-in tour tests use the existing
onboarding design QA flags. The tutorial map uses the existing example map
to shield location. Neither that example nor the Google Maps system reference
is a claim of live navigation.

A focused Done action takes the place of the keyboard toolbar in Log a Sip
and the account forms. The previous toolbar triggered invalid-frame diagnostics
during typing. Three seven-test runs covered entry, a first guided sip and the
dismissed guest prompt. All 21 passed with no runtime warnings in their test
results. The compact phone also completed the interrupted save through Journal
again. An initial full-screen tour test on iOS 26 missed the Debug text-size
override. Its heading stayed 28.7 pt high. The test now checks the measured
height. The cover applies the same override as the tabs. A separate iOS 18.6
run at the largest system category measured 57.5 pt and reached Later.
The native modal prevents taps on the tabs underneath it. They can still
appear in the automation hierarchy. Spoken focus requires VoiceOver acceptance.

### Keyboard and field boundaries

A centered tap could succeed when a tap 21 pt above center, still
inside the border, failed. The first five checks on the SE and iPad
missed inputs in sign-in, password recovery, verification and the two
sip editors. Profile setup and editing had the same problem. The shared
input includes the inset and honors a focus binding from the form.
The keyboard action has its own identifier. A test previously chose
the underlying Settings Done button through the verification sheet.
The verified dismissal leaves the blank password field and disabled
destructive action in the sheet. Cancel then closes the sheet.

Both phones and iPad ran ten focused checks covering sign-in, recovery,
setup and profile editing. Typing after Next moved from email to password
and from the new password to confirmation. The tests checked the local
enabled state and stopped before either submission. They used synthetic
data. Secure inputs can suppress the keyboard image in a capture.
The tests also checked the dismissal action’s coordinates and effect.

The email prompt initially appeared in link blue. The contrast
audit passed and the field exposed no link. Inspection of the SE
capture showed that it still looked actionable. A verbatim example
now uses the approved Roast Brown. The field remains empty, its label
is Email and Sign in stays disabled.

The SE showed another limit of testing the caret alone. With an empty
display name the Done bar obscured part of the field. An intermediate
change still left its bottom 26.5 pt behind Done. The editor now starts
with the required name and username. It keeps the photo warning at the
picker. A filled input identifies its purpose and its current value.
The checks clear and restore the name, type at accessibility5, edit the
username and optional fields and cancel. The custom Favorite Spots
input also accepts a tap 21 pt above center. Its previous text target
was 34 pt high.

## Settings, reminders and safety

Open the real Settings stack with the two-switch Debug preview. Use
`--ui-testing-mugsy-reminders` and `--mugsy-reminders-state=` with
`save-failure`, `unavailable`, `verification` or `safety` for the additional
states. The first two use the local notification backend. Verification
renders sample providers. Safety presents real report, comment and appeal
forms with synthetic data and inert submission handlers. The main Settings
account is signed out, so those screens do not imply a connected owner.

At accessibility5 the SE exposed a small overlap between Done and
the report, comment and appeal fields. The forms now reserve room
for the action. The report starts at three lines at large sizes and
still grows to eight. The three Simulator sizes checked the field
bounds, typed a statement, corrected a short appeal, inspected an
unsaved comment and cancelled. During one Max run the test service
waited for animation notifications. A one-second sample found the
app’s main thread waiting for events in all 400 samples. The tests
finished. This sample cannot establish device responsiveness.

The original account page equated an empty local queue with a current cloud
journal. A focused test reproduced that claim for two scopes. The page now
reads the snapshot once per render and lists drafts, unfinished saves,
photo cleanup and analysis separately. The existing retry handler processes
only cleanup and analysis. The export warning names private notes and safety
history before preparation. Both cancellation points precede any deletion.

The two switches use confirmed values. A failed initial load labels choices
unavailable and disables editing. A failed write can retry using the same
coordinator. Independent finger taps on the switch and label were checked
on the three Simulators. The Journal prompt previously had an 18 pt action.
A blank tablet Journal fit without scrolling, so the movement check now uses
populated data. A synthetic safety banner reproduced a 14.5 pt Review button.
Keyboard and cancellation checks include a failed comment edit and unsent
report. Operator decisions and authenticated recovery remain separate gates.

At accessibility5 the system reported the full Private label but showed
only the first and last letters on the SE. Distance had the same problem,
including on the larger phone. A first attempt using a Menu around a Picker
made the value visible but generated iOS 26 hierarchy warnings. The current
native Picker puts both pieces of text in its label at larger sizes.
The platform still presents the options, supplies the checkmark and applies
the existing binding. The standard two-column form remains at ordinary
sizes. A case reviewer always has the wider layout because the action
can be a sentence.

All three Simulators selected each default audience and restored the
original one. Reopening the distance menu left its selection unchanged.
The selection and the unavailable account state were checked together.
The twelve tests in this pass also covered an appeal and a Favorite Spot.
“Review” left Submit disabled. Completing the statement enabled it.
Cancel closed the form without sending the request. “Quiet morning”
remained the same height after selection. The previous selected weight
made the row grow from 75.3 to 137.3 pt on the large phone.

### Confirming a recommendation

A delayed recommendation to Marta let the sender select Ivy and change
the note while the original inputs were in flight. The control still
said Cancel although the request continued. The new sheet fixes the
submitted person and note together. It names the recipient while sending,
explains Close and unlocks on failure. A lost connection or timeout can
leave delivery uncertain. Check with the named friend before sending
again. The app still makes one request per submission. A later attempt
could be delivered twice if the first response was lost.

An unavailable reaction list incorrectly said All 0. Filters now wait
for counts. After a failed next page the user can keep the current
people and load more or start over. The cursor, request guard and
existing person IDs stay with the original list. At accessibility sizes
the sheet opens tall and spells out the reaction beside each person.

An isolated Debug host supplied three synthetic people to copies of the
active SwiftUI bodies with only local callbacks. The test submitted “Window
seat” to a local callback for Marta, suspended the response, checked the selection and note
and retried after a simulated timeout. It counted the two explicit
attempts and their inputs. Other cases covered empty and failed reads,
overlapping reaction pages, changing the filter, cancelling Unblock
and a failed unblock followed by confirmation. The pending indicator
uses the width of the original button. No real friend, account, post,
reaction, message or block changed. The host is outside the product.

### Reviewers and content owners

No privileged user was created. An isolated Simulator host compiles
the production form sources with synthetic content, no network client,
no media URLs and a service double that cannot apply decisions. Only
the signed-out boundary uses the real Settings stack. The host, its
tests and the fabricated records stay outside the app targets.

- The native picker displayed “No enf…t action” on SE. The new control
  displays the full selection and keeps its existing action codes.
  Cancelling confirmation leaves the reason in place. Whitespace
  trimming and limits match the original validation. A simulated
  failure offered Refresh case without a receipt. Refresh kept the text.
- The reporter gets a status update. An enforcement action can expose
  the reason to the affected member. The appeal summary goes to the
  member who appealed. Starting a review leaves the case open. Tests
  checked these choices before and during confirmation. See the
  receipt projection in `20260722100000`, the report action in
  `20260913035953` and the appeal summary in `20260913035050`.
- The shortened end date and time fit at accessibility5 on SE. In the
  author form the editor ended 20.5 pt below the top of Done. Scaled
  spacing moved the bottom of the field 8.5 pt above it. The same
  bounds check passed on the other phone and tablet.
- A missing image disabled approval. A conflict or technical failure
  did not offer a decision. The existing scene cleanup, expiring
  previews, role checks and service operations remain unchanged.
  A signed-in reviewer and real delivery remain unverified.

## People and Activity

For People, use `--ui-testing-people-hub-design-qa`. The populated fixture
keeps an incoming request, three suggestions and two friends. Add
`--people-state=pending` for the disabled request, `unavailable` for a hub
error or `contact-error` for a failed private invitation. Both invitation
sheets get no client in design previews. The repeated private invitation
label is now distinct from the existing Share profile action. Cancelling the
education does not enter Contacts. The QR preview uses the existing example
link and does not exercise a scan.

At the largest size on iPad, the default vertical swipe started on Mugsy.
The invitation button stayed at y = 1316.5 pt. A swipe below the character
reached the action. Sharing the drag alone still intercepted scrolling.
Waiting for a deliberate drag and disabling gaze tracking with Reduce Motion
allowed the same scroll to reach y = 971.5 pt. A separate swipe starting
directly on Mugsy passed with motion enabled. The gesture is shared by empty
states in Feed, People, Activity, Saved, lists, local profile and Motion Lab.
The identity master, tap cycle and renderer are unchanged.

For Activity, use `--ui-testing-activity-inbox` and optionally
`--activity-inbox-state=` with `offline`, `empty`, `actions` or
`unavailable`. The first load in the offline case fails once before a real
store refresh against synthetic rows. The Read all check verifies no reminder
opens. The weekly reminder keeps its date. A failed resolution offers Journal.
These checks do not send a push or change an app icon badge.

The maximum-size SE screenshot split the final letter of “brewed” because
the date consumed a second column. The title and message now use the full
remaining width. Artwork stays centered across both read states. The status
component's 13 uses span Activity, People including legacy and public-profile
fallbacks, the recipe adaptation sheet and Favorite Spots. All sit in scrolling
content. The new layout drops the decorative symbol at accessibility sizes.

## Profile, identity and sharing

Use the existing Debug flags `--ui-testing-editorial-owner-profile-design-qa`
and `--ui-testing-editorial-profile-design-qa`. Owner variations use
`--profile-state=` with `long`, `empty`, `local`, `edit`, `spots-saving`,
`spots-error`, `incoming`, `blocked`, `passport`, `share`, `post`, `friends` or
`text`. These previews supply no authentication and confer no remote access.

- Local stats overflowed the compact viewport. The revised counts use
  the existing StatBox. Local Top Cafes, Favorites and Wishlist had empty
  closures for detail and Log. Read-only rows keep the score, category,
  address, count and status without offering an action that does nothing.
  Saved routes with real action handlers retain both.
- Public stats, photos, places and tabs keep their identities and loading
  callbacks. Owner-only actions stay behind the same check. On iPad and both
  phones, Cancel on the Block dialog left the request available. Decline
  request grew from 16 to at least 44 pt.
- In Favorite Spots, selection, back, reorder and cancellation are local
  until Save. The button locks as soon as it is pressed. A pending fixture
  disabled editing and a failure fixture retained all rows. Image selection
  in Edit profile has its own immediate consequence.
- Preview and friends errors used a loopback client. A URL launch opens
  over Feed. An in-process Simulator check opened the same profile link from
  Journal and returned to Journal. Neither path resolved a real profile.
- At the largest size the selected Favorites segment originally started
  23 pt outside the SE window. Scroll to the active option with larger text.
  Consumers include Feed, capture contexts and audience, Saved, post privacy,
  edits, profile, public filters and design previews. Scoped checks kept
  Favorites, Everyone and Elsewhere in bounds.
- The preview and external sharing confirmation remain separate. Fixtures
  cannot create links. Tests cancel before delivery. Both formats retain
  their pixel sizes. In the compact image, Bad Bunnies Coffee and Babas on
  Meeting now fit on two lines.
- Audience Defaults exposes the independent Taste Passport setting. The
  regular grid has no new Passport entry. A fixture mounts the conditional
  projection and explanation separately. Retry and the explanation measured
  under 17 pt before. The probes require at least 44 pt. The focused profile,
  sharing, People, Activity and safety unit run passed all 86 tests in eight
  suites.

## Archive and reflection

- A six-entry account projection supplies two months and the same date a
  year earlier. The Home entry has a saved bookmark. A private note contains
  “bookshelf”. All three Simulators found the relevant drink without printing
  the note, showed a distinct miss for “bookshelfzzz” and cleared it with
  the keyboard open. A full-screen Archive hides the underlying Journal.
- At maximum text size, scrolling the old Journal on iPad stopped responding.
  A local sample showed main-thread SwiftUI layout repeatedly placing lazy
  children. Mount the bounded recent sections together. Keep Archive months
  lazy. Size each horizontal strip from up to eight Archive captions or ten
  reflection captions. Start a photo when it first enters view. Later swipes
  no longer stall in the same fixture. Opening the monthly sheet hides the
  underlying dock. Closing the sheet restores the Journal tab.
- The mode and coffee controls measured 32 and 36 pt respectively before
  the change. Tests require at least 44 pt and retain Cafe while switching
  timeline, calendar and map. The native calendar owns individual date cells.
- An in-flight bookmark disables the row action and menu item. A failed
  removal keeps the confirmed entry in place and offers another tap.
  Three unit tests exercised concurrent rows, retries and duplicate begins.
  The service method and its account and visit arguments are unchanged.
  Reopening after a signed-in change still depends on the next canonical read.
- The anniversary test originally looked for Close sip on a pushed page.
  That control belongs to the post-save route. The corrected check waits
  for Retry on the loopback read and uses Back. The starting memory remained
  visible on return. It does not establish a successful remote read.
- The monthly screen exposes a direct explanation of what is shared. The
  image uses regular serif Mugshot text and the existing journal pose.
  Confirmed the actual local image with a synthetic 36-sip summary. Year
  and tagged-person samples are separate Debug states. Five search,
  milestone and reflection projection tests passed.

## Weekly Pour

- The baseline SE cover's privacy line ended below the footer. The AX5
  next button grew to 157.5 pt on SE and over 219 pt on the Max and lost
  part of its label. Larger screens also split weekdays into letters.
  The revised control fits in 100 pt or less in these tests, the date
  moves above its drink, and chapter labels change without crossfading.
- Compare the same five fictional sips. At standard size the standout
  drink, score, place and caption cue fit on the SE. Photo-free art no
  longer asks the reader to tap a photo. The tall caption only occupies
  space on its own face. Swipe back and forward resets it. An unavailable
  photo never uses the photo-free illustration. Simulated retry restored
  the image without turning the memory or losing the caption. A follow-up
  accessibility check found overlapping target frames while Retry was on
  screen. The reader can now open and close the saved caption before retrying.
  The separate controls have nonintersecting frames.
- With all five sips private the initial card cannot be shared. At maximum
  size the original placement left a sliver of the switch above the SE
  footer. The final test checks its full bounds, includes those five counts,
  closes the preview and verifies a fresh disabled state. A mixed preview
  goes from three to five. The renderer receives the same aggregate model.
- 39 of 39 UI checks passed across three Simulators. After the retry and
  caption split, all 15 affected checks passed again. The separate
  pure runner passed all 34 checks covering intervals, account ownership,
  privacy, invalidation and retries. Data-source tests used local requests.
  OS sharing, authenticating and real protected reads remain outside this run.

## Home and Recipes

- Setup keeps Quick log available before a method is chosen. The largest
  setting hid Change below the selection in the earlier build. Returning
  from a picker brings the selected setup into view. The optional timer,
  Skip guidance and Save draft and exit have distinct actions. Skip in
  the actuals sheet explains what will be cleared.
- The first linked-component run on the SE saved a recipe with no ingredient.
  XCTest hit Save while the Add ingredient row was partly covered. The editor
  now keeps Save in the navigation bar. The check requires the ingredient
  editor to open and the recipe to remain unsaved. The keyboard exposes one
  Done action even when a form presents another form. Focused email and drink
  fields previously lost 12.5 and 14 pt of their borders respectively on
  the SE. The regression checks compare the entire field to the footer.
- Saving a 121-character recipe name originally left the error at the
  end of the form. The same error layout as Edit Sip now appears below
  Save. Deleting the last letter and double tapping Save produced one
  version. A center tap on the SE could also miss a measurement because
  the number editor occupied only the trailing edge of the row. The
  whole row now focuses the field. A second check records zero, requires
  rejection without a receipt, goes back to Edit preparation, corrects
  it to 18 g and opens the single saved record after relaunch.
- The recipe measurement row originally extended 22.5 pt behind Done.
  The border check uses the full field frame. The editor and private
  make now reserve the extra inset. The existing store still validates
  and saves. Successful completion ends the view’s pending autosave
  and disables a second submission during dismissal.
- A new, unsaved make could open Draft unavailable on both iPad and the large
  phone. The destination captured the collection before insertion. Read the
  same transient dictionary through a binding in the destination. Keep the
  editor stable by attempt ID and leave all writes with the workspace.
  A blank make still cancels without saving. A named make can be kept for
  later and then discarded.
- The authoring tests had targeted the retired Coffee creation tile.
  [Home Sip V3](../../HOME_SIP_V3_AMENDMENT_2026-09-18.md) keeps Coffee as a
  historical template. New coffee recipes use Preparation. The revised
  journeys still save six independent recipes, check the exact creation name,
  link version one, test a pour-over at 60, 180 and 300 g, resume a cold brew
  after relaunch and finish without a photo or rating.
- The old comparison menu failed to open on iOS 18.6. A native chooser keeps
  the date and score, then opens the existing comparison sheet. Measurements
  are scoped to that sheet because the detail behind it can contain the same
  values. The new assertions require both Coffee at 18.5 g and Yield at 34 g.
  Unset quantities stay unknown. A unit can stand alone and hidden fields
  stay hidden.
- A separate Debug fixture uses synthetic projections, a temporary guest
  workspace and no account. It presents the same version terms and action
  rows. A restricted source cannot confirm public attachment. Loading is
  distinct from no attached recipes. An unavailable photo has its own retry.
  A separate published post leaves the private note in the journal. The
  fixture cannot authorize an account, publish a post or confirm access.

### Two recipe audiences

The Home make, the new post and an attachment represent different
decisions. Settings called the Home starting audience Private.
That describes the saved make. Both the central Share path and Share
this make in the library start a new publication draft at Friends.
An existing publication draft can retain its prior audience.

With Full details, Review could show “Recipe · Private” in the
publish action even when the member had approved the original
instructions for Everyone. The permission sheet identified the version,
but the review only said that the selected audience was approved.
Two existing operations explain the difference.

1. A named recipe created with a visit has its own version.
   The Home submission omits the instruction steps from this preparation.
   The source version used in the make remains separate.
   The setup worker calls `configureRecipePublication` for the visit
   version when the post has a recipe contract.
2. Independently, `HomeRecipeSharingConsent` passes the saved version
   ID and the sip audience into a confirmed attachment. The setup
   worker submits those approvals to `set_home_post_recipes_v1`.
   In `20260915212702_home_recipe_workspace.sql`, lines 246–282,
   a Friends approval can widen Private to Friends. An already public
   version remains public. Approval for Everyone can enable reuse and
   public access for eligible instructions. The post recipe’s audience
   does not override this approval.

The interface now identifies the two settings separately. The notice
and publish action read the stored approvals, including during recovery
without a picker. Mixed or unrecognized approvals never imply Private.
Changing the sip audience retains the existing reset to Name only.
Changing the post recipe alone has no effect on the saved attachment.
No extra lookup, permission, acknowledgement or change to an original
version was added.

Read-only hashes matched the repository bodies of
`materialize_visit_recipe_version`, `get_recipe_projection_for_visit_v1`,
`configure_recipe_source_rights_v1`, `set_recipe_visibility_v1`,
`set_home_post_recipes_v1`, `get_home_post_recipes_v1` and
`get_home_recipe_content_v1`. These checks read catalog metadata
only. They cannot confirm an actual grant or the outcome when one
step fails. Aligning the two scopes would change existing sharing
rules and requires a separate decision.

In a local example, the sip was Everyone, the post recipe was
Private and the original instructions were approved for Everyone.
Changing just the post recipe to Friends kept the approval for
Everyone. Changing the sip to Friends reset the attachment to
Name only. A second example restored an approval without a version
picker. The first-save notice also repeats the approval.

At accessibility5, adding every audience to the button made it
570.5 pt tall on a 667 pt SE. The separate explanation now sits
above Publish and remains part of its accessible name. Both phones
and iPad checked that the button used less than 40% of the screen,
a slow drag across it kept Review open and a tap opened the notice.
The full access reminder fit above the bottom of the scrolled sheet
and below its navigation bar. Back kept the approved instructions.
The tests did not publish a post or acknowledge a policy remotely.

### A private make in Recent sips

The initial row said Home and Unrated. It never identified the audience.
On SE at accessibility5 the drink stayed at 15 pt and the month split
across three lines. A lock and explicit private label now precede the
adaptive title. The date can use its own line. The rating and any post
in progress have separate lines. The profile count names the sip posts
it counts when makes are present. A single horizontal rule replaces the
divider that rendered vertically through the row and Archive.

The standard local fixture has a synthetic user without an authenticated
session. Composer and Journal see that user's local workspace. The Home
destination sees the guest library. To isolate navigation, run with
`--ui-testing --ui-testing-reset --ui-testing-home-guest`. It uses the
existing guest session and the test tab shell. The same-owner tap still
returned to Journal with the original nested navigation stacks. The Home
stack now owns this selection, as it does for the Home collection. My make
resolves an ID in the active workspace. Draft restoration still belongs to
the existing preparation and editing routes.

On both phones and iPad, Quick log saved a private, unrated drink. The
Journal row opened the correct name and private label at both standard
and maximum text. Back reached Home. Done restored Journal. In the
mismatched fixture the destination showed Make unavailable, with no
name or sharing action. After the three tests, inspection of both
isolated workspace files on each device found the two expected guest
makes, one separate local-user make and zero attempt drafts. No account
credentials or remote account transition were involved.

## Target sizes and native controls

The clipping audit passed on the list invitation. At display resolution,
the first stroke of “Role” and the start of “cafes” were missing.
The rounded native cell still masked a clear row with zero insets.
The first letter of a recommended drink, the recipe version and the
book icon on My make showed the same problem. The recipe rows now use
native margins. Full-resolution inspection on the Pro Max confirmed
both headings and the book. The invitation and recipe tests compare
the text bounds with the cell as well as checking behavior.

Restoring all default margins also triggered a clipping diagnostic
at the largest text size on the SE invitation. The role block now
uses 12 pt horizontal insets. The shorter explanation names what editors
can change and what viewers can do. On that phone, the recipe permission
action also fell below the first view. The sheet now keeps the proposed
audience, what others can copy, the effective time and confirmation
together. Both phones show the full action on the first screen at the
default text size. A restricted version still offers no confirmation.

The region audit alone was insufficient. The installed share sheet passed
the hit-region and clipping checks, but a tap 21.5 points below the center
of Cancel missed. A center tap succeeded. The system reported 28.5 pt on
the SE and 36 pt on the two newer Simulators. The same problem affected
Cancel in account verification and profile editing and Save in Edit Sip.
Tests for those actions tap 21 points from the center and require a visible
consequence. The edit uses a local failure and checks the retained caption.

Setting only the frame of a label enlarged it on iOS 18. With iOS 26 the
shared toolbar background still constrained interaction. The app and
share extension now use a common SwiftUI toolbar item. It keeps native
placement and the original Button, with a minimum size, a rectangular
content shape, disabled styling and a pressed response. On iOS 26 this
item opts out of the shared background. Edge taps also opened Sip actions
and the profile safety menu and returned from an opened sip. The built-in
recipe addition button opened the template picker. The toolbar tests check
the resulting screen because a system menu can report an inaccurate hit
region. System pickers and dismissal gestures keep their existing owners.

The Home disclosure had the opposite problem. Touches 21 points from
the center could open it, but its reported height was 28.3–28.5 pt and
More bag details measured 26 pt. The new labels include the space needed
for a full target. Quick log, guided capture and the bag editor reported
52 pt at default size. Opening and closing the details retained Afternoon
matcha and the typed roaster. The guided test kept the Espresso name and
returned to its private receipt after a share preview.

## Dock, notices and accessibility

- The initial session notice covered Feed at large text sizes. Retry measured
  33 by 14.5 pt on iPad. Notices take their own space above the active tab.
  The full explanation opens from Session issue when it would crowd the
  screen. The fixture checks the 44 pt minimum, title position, Add and
  dismissal. Its Retry has no account service attached.
- An isolated notice did not show what happens during several failures.
  At accessibility5 the SE reminder alone used 612.5 pt. With three
  notices the Feed title sat below the display and Journal would not
  respond. To reproduce, add `--ui-testing-offline-session` and
  `--ui-testing-notice-examples` to the isolated launch and set
  `--ui-testing-accessibility-xxxl`. These examples have no account
  connection. A single stack holds the existing notices and preserves
  the recovery banner’s dismissal state. Above 40 percent of the
  available height, it scrolls independently. At large text the full
  safety row opens Review. Its accessible value includes the decision
  and the additional count. The session and reminder buttons open
  their own messages.
- Scrolling the first revision could draw part of Try again under the
  clock. The notice area now clips to its bounds. On the SE an XCTest
  swipe from the bottom of the short list produced no movement. A drag
  inside the list brought Try again entirely into view without opening
  an alert or invoking retry. On all three devices, switching to Journal
  and tapping Try again removed just the sample reminder. The session
  action and selected Journal remained accessible. A second run on
  the SE set iOS itself to the largest accessibility category. The
  entire system reminder message and Close fit in the display. The
  simulated retry still removed only the reminder.
- Contrast diagnostics identified text inside an apparently visible region
  underneath the dock. The three scrolling tabs now end at the dock. Map
  keeps its original camera bounds. Undo in Saved reserves its actual
  height. A fully retracted Feed selector still exposed Friends under the
  fixed header on iOS 26.3.1. Its view leaves the tree while retracted.
  Selection and measurements stay with the tab.
- The contrast check covers Saved, Journal, Feed, Cafe and Home. SwiftUI
  preloads rows beyond the scroll frame. When the system flags text below
  the viewport the test requires that specific element to become fully
  visible and repeats the audit. Text above the viewport must match the
  label and offset of a fully visible element in the preceding audit.
  Unmatched warnings fail the test.
- The Journal accessibility tree names the drink, cafe and locality,
  audience, score, missing photo, caption and separate actions. The artwork
  opens the matching detail. Its Mugsy pose is decorative. These checks
  follow the first memory's nested accessibility groups in order.
  Audience, score, missing photo, drink, cafe and caption precede Like,
  Comment and Open. A flat query mixed in other cards' actions. Tests
  use the accessibility tree and actions. Spoken output and hardware
  focus navigation remain unverified.

## Widgets and place import

- The two extension targets now include the native color source. The
  widget timeline, four URL destinations, import command fields, app
  group, search service, append operation and main-app delivery policy
  are unchanged. The small widget uses one full-widget URL. Medium
  retains four links.
- The UI-test root intentionally skips restoring a session. With the
  usual loopback configuration it left a new shortcut pending in
  Checking. The URL tests explicitly use an unconfigured service in the
  isolated shell so that status is settled. They ignore another test's
  pending preference and open each URL through the OS. The route unit
  test separately verifies persistence until consumption. The account
  gate, returning to Saved, Camera choice and cancellation, Cafe, Home,
  Journal, missing recipe and missing recent sip use no account or camera.
- In the earlier share view, a selected result took precedence over the
  error state. Review and failed-save captures were identical. The form
  now shows the failure and retry, with the existing values. Missing place
  identity offers a different result. The previous receipt promised a
  sync on next launch. The new one is about the local request only.
- A separate Simulator host uses the same view source, two synthetic
  map items, an optional long list, no network and an in-memory append
  substitute. A failed first append followed by a double tap on Try again
  produced two attempts and one request, preserving the list, private
  note and disabled Want to Try. Changing the selected place retained
  those fields. Cancel left zero requests. The widget host injects
  small and medium families at fixed preview sizes.
- On iOS 18, a multiline search editor inserted a line break when the
  Search key was pressed. Changing field type on focus lost keyboard
  input. An intermediate multiline overlay still left a clipped field
  in the iOS 26 accessibility tree. At accessibility sizes the full
  query now wraps in an edit button. One tap focuses a single-line
  native editor. The keyboard submits a search. A failed search brings
  the retry into view. On SE, the editor originally scrolled just the text
  above the keyboard predictions. The updated check includes the
  private note’s 12 pt lower inset.
- Recovery previously offered Keep in Want to Try unconditionally.
  The actual coordinator clears the list destination while retaining
  the original Want to Try value. The recovery action now reflects that
  choice. The message also explains deferral without revealing the note.
  The existing access-loss policy still requires a destination and a
  permission error. Connection failures stay queued.
- An isolated sender supplied only whitespace to the system share sheet.
  The installed extension opened Find a cafe on both phones and iPad.
  Search returned to Which cafe? without a Save action. Done hid the
  keyboard. Cancel dismissed the extension. No destination was selected.
  The SE returned to the sender’s share options. No search result, real
  queue append, account check or sync is implied.
- On the SE Home Screen, the installed small widget opened Cafe with the
  photo alternative. Medium exposed four separate actions at least 69 pt
  wide and 75 pt high. Tapping Home opened the Home composer with Quick
  log available. The Repeat and Camera routes were exercised through URL
  dispatch. Tinted rendering and other hardware configurations remain
  unverified.

## Verification record

The last production source change in this branch is `61a8520`. The last
test change is `8f93ee2`. The Debug `MugshotTests` build included the app,
widgets, share and notification extensions, unit tests and UI tests.
The local fixture checked the loopback configuration and empty analytics
token before launch. The numbers below combine focused runs on successive
revisions. They are counts of results, not code coverage.

| Evidence | Scope | Passed |
| --- | --- | ---: |
| Unit | `sourceUnitsSE` at `0dc7355`, 16 XCTest cases and 610 Swift Testing cases in 49 Swift Testing suites | 626 |
| App UI, SE | 238 applicable tests | 238 |
| App UI, Pro Max | 238 applicable tests | 238 |
| App UI, iPad | 240 applicable tests including rotation and the specific invitation scroll viewport | 240 |
| Supplemental | 105 distinct cases, including isolated presentation, failure, delayed response and system host tests. SE 104, Pro Max 103, iPad 102 | 309 |

The 240 distinct app UI tests account for 716 device results. Six
superseded tests have unconditional skips in the repository. The live
owner notification test requires hardware. The hosted Home workspace
integration test is outside the local unit run. The invitation scroll
fixture requires both a visible Mugsy and an invitation action below
the fold. Only iPad supplied that combination. The app supports iPhone
portrait only.

The last changes after the unit run affected Map and photo presentation
and the associated UI checks. The final focused runs included the following.

- `photoCheckSE`, `photoCheckMax` and `photoCheckPad` passed eight cases
  each. These include the Journal media frame, pager, zoom, failure,
  interruption, retry and recall. `mediaShapeSE`, `mediaShapeMax` and
  `mediaShapePad` each passed four additional isolated photo checks.
- `mapCheckSE`, `mapCheckMax` and `mapCheckPad` passed 19 cases each.
  `realLocationSE` also exercised the largest system text setting.
  `safeRotationPad` passed the orientation journey with the system in Dark.
- `equalRatingSE`, `equalRatingMax` and `equalRatingPad` repeated the
  full Cafe recovery journey with the explicit half-star checks.
  Repeated cases count once per applicable device.

Four selected results retained the [UIKit Map menu warning](#map-saved-and-cafe-lists)
on iOS 26. The prior keyboard frame warnings did not recur in the
selected verification runs. Two grouped Pro Max runs timed out during
`testMemoryAndLogContrast` with accessibility audit error `-56`.
The same test passed on its own in Light (`contrastRepeatMax`) and
Dark (`shadowMax`). Keep those timeouts in the history. They do not
demonstrate repeatability in a single uninterrupted suite.

The compiler reported skipped intent metadata extraction for targets
without that framework. Earlier compilations also reported unreachable
code after existing test skips. A Debug build and a widget tap do not
verify the live Shortcuts catalog.

The local walkthrough pairs images at equal scale and includes the
test name, device, fixture and result when available. A direct Simulator
image has no test result. The downloadable log retains baseline failures,
diagnostic experiments and superseded test names separately from the
selected checks. Accessibility evidence includes the element tree, hit
regions, clipping, contrast and traversal through controls. Spoken
VoiceOver behavior remains unverified.

## Boundaries

The review preserves service, schema, ownership, retry, account, analytics and
release contracts. No linked backend writes, hardware acceptance, archive,
distribution, version bump or deployment are part of this evidence. The
previous TestFlight hold and other branches' acceptance conditions remain.
