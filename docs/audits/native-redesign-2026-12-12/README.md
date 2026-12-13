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

## Map, Saved and cafe lists

The app keeps the map mounted. A result panel uses 36 percent of the
available height while focused and up to 55 percent when browsing. Selecting
a pin with coordinates on a compact phone starts at the existing 258 pt
detent at standard sizes. More details, a swipe, and Close keep their
original destination. On iPad the search panel is bounded to 484 pt.
The camera, zoom thresholds, scores and ranking inputs are unchanged.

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

## Settings, reminders and safety

Open the real Settings stack with the two-switch Debug preview. Use
`--ui-testing-mugsy-reminders` and `--mugsy-reminders-state=` with
`save-failure`, `unavailable`, `verification` or `safety` for the additional
states. The first two use the local notification backend. Verification
renders sample providers. Safety presents real report, comment and appeal
forms with synthetic data and inert submission handlers. The main Settings
account is signed out, so those screens do not imply a connected owner.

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

## Dock, notices and accessibility

- The initial session notice covered Feed at large text sizes. Retry measured
  33 by 14.5 pt on iPad. Notices take their own space above the active tab.
  The full explanation opens from Session issue when it would crowd the
  screen. The fixture checks the 44 pt minimum, title position, Add and
  dismissal. Its Retry has no account service attached.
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
- Widget previews and the standalone form are presentation evidence.
  They do not verify SpringBoard, the system sharing host, Apple Maps
  responses, app-group delivery, signed account access or server sync.

## Boundaries

The review preserves service, schema, ownership, retry, account, analytics and
release contracts. No linked backend writes, hardware acceptance, archive,
distribution, version bump or deployment are part of this evidence. The
previous TestFlight hold and other branches' acceptance conditions remain.
