---
document_type: living
status: current
last_verified: 2027-01-01
---

## Cafe Details — development preview, 2027-01-01

| Area | Implemented | Still to establish |
| --- | --- | --- |
| Cafe information | Native header, Apple Maps and actions. One Places UI Kit Essentials card offers Overview with hours and a separate Reviews tab. Native controls remain available without a card. Eligible locations retain an external link. | Check tab behavior on device, production key and release privacy |
| Development matching | [Configured Debug builds](LOCAL_CONFIG_SETUP.md) check a unique Apple-to-Overture storefront, then require agreement across three IDs-only Google searches. Viewers can hide a listing or choose a replacement. | Live end-to-end testing of the new rule and broader wrong-branch checks |
| Location review | Account-bound lookup, private suggestions, individual reports and offline classification. Pilot corrections stay separate from shared review. | Migration deployment, authenticated acceptance and ongoing branch review |
| Cafe activity | Caller-visible cafe average, personal history and distinct friend and public sip groups | Account-backed acceptance across different audiences on device |

## Saved and Map — development preview, 2027-01-01

| Area | Implemented | Still to establish |
| --- | --- | --- |
| Saved | Recipe entry, individual cafe cards and a Map shortcut for the current results | Owner review of density, filters and return to Saved |
| Map | All combines visible-area Apple searches with existing pins. Unrated discoveries use mint. The Saved map retains its ordered cards, pins and missing location count. | Owner review of coverage, panning, retries and saved locations |

## Log a sip and share — development preview, 2026-12-30

| Area | Implemented | Still to establish |
| --- | --- | --- |
| Add | Photo setup, ratings, personal notes, review and saved receipt | Owner acceptance of camera, edits and recovery on iPhone |
| [Share a sip](REPAIR_SHARING_STATUS.md#sharing-a-saved-sip) | Native image sharing, Receipt, Prints, Edge, crop and selection, Story and Post sizes | Device and destination acceptance, including direct Stories with provider configuration |

## Private imports — restricted pilot, 2026-12-31

| Surface | Implementation and remaining gate |
| --- | --- |
| [Share and Imports](SOCIAL_IMPORT_PILOT.md#confirm-in-the-share-sheet) | Build 77 reopens pending private reviews in the sheet, checks the postal town, combines verified duplicate listings and shows populated addresses or recipes for approval. A confirmed single cafe closes the sheet. The app files the decision on activation. Physical acceptance from both apps remains open. |
| Public evidence | Timed OCR, speech, published text, place clues and selected images across supported media. Source access and blinded accuracy remain unmeasured. |
| [Enhanced imports](SUPABASE_RELEASE_WORKFLOW.md#share-sheet-access) | One user opted in on iPhone. The $10 monthly pilot budget is live with no count or expiry for that account. Two real checks reached the owner's library on build 71. Build 72 received an enhanced TikTok result inside the sheet and needed a manual address correction. Direct Reel delivery, broader accuracy and wider release remain open. |

## Shared posts — development preview, 2026-12-27

| Area | Implemented in Debug | Still to establish |
| --- | --- | --- |
| Cafe branch checks | [Build 67](SOCIAL_IMPORT_PILOT.md#checking-visits-and-branches-in-build-67) checks matching locations before shortening the list and can keep a later spoken stop. | Missing, conflicting and oversized search results can still require review. The reader remains a development pilot. |
| Spoken visits and recipes | [Build 66](SOCIAL_IMPORT_PILOT.md#reading-names-amounts-and-subtitles-in-build-66) reads embedded timed text, keeps some disputed amounts for review and can flag a withdrawal across duplicate shares. | A missing language model, inaccessible post or ambiguous correction can still leave incomplete or wrong details. The public reader is a development pilot. |
| Shared post corrections and retries | [Build 65](SOCIAL_IMPORT_PILOT.md#checking-corrections-and-retries-in-build-65) checks for missing or conflicting amounts, keeps a correction with its subject and preserves a verified post on retry. | A partial check may leave a link. A missing tag, unclear sign or ambiguous serving can still require review. |
| Recipe directions and cafe regions | [Build 64](SOCIAL_IMPORT_PILOT.md#checking-directions-and-regions-in-build-64) separates an instruction from the last measured caption row and checks a shop's stated region against candidate addresses. | Alternatives and incomplete directions can need editing. A name alone may require a manual location search. |
| Shared titles and signs | [Build 63](SOCIAL_IMPORT_PILOT.md#checking-shared-titles-signs-and-recipe-cards-in-build-63) checks a tagged address against a timed sign and a printed amount against the shape of a possible fraction. A repeat can bring a new warning. | Unreadable content, incomplete lists, incorrect numbers, voice and street matches still need review. |
| Recipe collections and place checks | [Build 62](SOCIAL_IMPORT_PILOT.md#checking-the-evidence-for-each-recipe-and-place-in-build-62) keeps separate yields and directed corrections with their cards. A second reading can challenge a printed amount. Pending private reads preserve excluded names. | Check incomplete lists, signs, measurements and addresses. A result can still be wrong or missing. Native source app shares and owner acceptance remain separate. |
| Tagged names and unclear measures | [Build 61](SOCIAL_IMPORT_PILOT.md#checking-the-address-and-the-serving-in-build-61) keeps the tagged name visible beside a different listing, checks numbered stops and marks missing quantities. A richer result from a second link can require review. | A post can still omit a stop or leave an incorrect measurement. Verify the saved listing and instructions. Direct imports remain a private pilot. |
| Coffee guides and recipe cards | [Build 60](SOCIAL_IMPORT_PILOT.md#reading-coffee-guides-and-recipe-cards-in-build-60) can connect a guide to a single town, compare speech timing with signs and read separate columns of ingredients and amounts. | Mixed lists, competing towns and crowded cards can be incomplete. Check the business, branch and every amount before saving. |
| Alternate descriptions and directions | [Build 59](SOCIAL_IMPORT_PILOT.md#reading-alternate-descriptions-in-build-59) compares compatible caption versions and can include a missing measured ingredient in a draft for review. | A contradiction, interrupted read, different serving or uncertain title can leave only the written list. Check the original, including the directions. |
| Visits and measurements | [Build 58](SOCIAL_IMPORT_PILOT.md#checking-visits-and-amounts-in-build-58) checks for coffee stops along a route and compares measurements across the post. | A missing town can leave a name without an address. Ambiguous units, extra amounts and instructions for a separate batch can require review. |
| Later ingredients and competing branches | [Build 57](SOCIAL_IMPORT_PILOT.md#reconciling-a-caption-and-its-media-in-build-57) checks a list against the written drink and ranks matching towns for address review. | Captions may omit the branch or mix several servings. Verify the address, recipe and any linked preparation. |
| Portions and preparations | [Build 56](SOCIAL_IMPORT_PILOT.md#keeping-a-preparation-with-its-drink-in-build-56) checks a drink against a separate preparation and keeps uncertain amounts out of quick confirmation. | An unfamiliar heading, missing card or unclear batch reference can still leave an incomplete drink. Confirm amounts and links in review. |
| Cross-checking a post | [Build 55](SOCIAL_IMPORT_PILOT.md#checking-the-whole-reading-in-build-55) checks warnings before filtering text, reads sentences from long narration and holds conflicting measurements or uncertain serving references for review. | Unfamiliar wording, missing or inaccurate speech, brief text and incomplete place listings can still lead to missing or incorrect suggestions. |
| Incomplete posts | [Build 54](SOCIAL_IMPORT_PILOT.md#reviewing-incomplete-posts-in-build-54) separates subtitle labels from speech, retains useful caption details if a photo is missing and checks each slide description for warnings. A second share can recover details after a timeout. | A platform may omit a track or location entirely. Unfamiliar posts can return false suggestions or none. |
| Addresses and recipe cards | [Build 53](SOCIAL_IMPORT_PILOT.md#reading-cards-and-addresses-in-build-53) separates cafe pins from portions. Addresses can refine an unconfirmed branch. The reader compares labelled amounts, photo directions, batch references and corrections. | Coverage on unseen posts and real photos, heard corrections, unlabelled images and unsupported languages |
| Shared post evidence | [Build 51](SOCIAL_IMPORT_PILOT.md#reading-the-whole-post-in-build-51) reads available captions, tags, subtitle cues, speech, photo descriptions, images and signs. [Build 52](SOCIAL_IMPORT_PILOT.md#separating-recipes-in-build-52) checks repeated measures before adding a second recipe. Early drafts can finish in Saved. | Missing or misplaced details, mixed posts, batch links, physical share coverage and distribution approval |
| City tags | [Build 50](SOCIAL_IMPORT_PILOT.md#city-tags-and-cafe-filters-in-build-50) installed and launched on iPhone. The isolated iPhone reader and Simulator found one Maps address from a previously missed TikTok. The Simulator confirmed it and filtered the saved cafe by city and import source. | Native TikTok handoff, personal library review and broader city, language and branch coverage |
| Device check | Three build 36 iPhone checks received only links from TikTok and Instagram | 24 distinct authorized shares on physical hardware and separate repeats |
| On-device reader | In build 46 an isolated iPhone extension checked all three ordinary public links with the Mac reader off. A sign can highlight a matching branch for review. The installed extension reopened a prior review. Fresh library saves passed in the unpaired Simulator. An interrupted check can retry once. | Broader post coverage, speech availability across devices, end-to-end owner acceptance and distribution authorization |
| TikTok recipes | Build 47 installed and launched on iPhone. An isolated iPhone reader found nine recipes and two linked preparations in four previously missed posts. The Simulator saved all eleven after confirmation and recovered all four earlier bookmarks for review. | Native TikTok share acceptance, other layouts and independent accuracy checks |
| Tagged cafes | [Build 49](SOCIAL_IMPORT_PILOT.md#instagram-locations-and-share-feedback-in-build-49) installed and launched on iPhone. An isolated phone check and the Simulator matched a Reel's city tag with a caption pin and street. The Simulator verified direct, deferred and repeat saves and the prior tagged TikTok. A business tag without caption or spoken name passed locally with synthetic input. | Live business-only Reel, other naming and address formats, native share acceptance and distribution review |
| Share feedback | Build 49 moves Mugsy during reading, search and discovery. Simulator recordings show motion and the confirmation reaction. Tests cover motion reduction and one-time haptic choices. | Physical feel of the taps and native platform handoff |
| Paired Mac | The owner saw a checked Reel and shared a new public TikTok. Build 44 launched in place on iPhone. Readback found the earlier drink once. Four URL-only Simulator shares reached private saves. A separate correction test preserved the original version. | Physical correction acceptance, controlled device matrix, production rights, reliability and cost at scale |
| Reading posts | Supplied caption, local image and frame text, English speech verified on one iPhone with a generated clip | Approved ordinary link access, creator rights and independent accuracy on real posts |
| Private results | Mixed review, per-item receipts, linked batches, cafe attribution, recovery in Saved | Hosted retry and owner checks, optional list audience guarantees and release acceptance |

The [pilot protocol](SOCIAL_IMPORT_PILOT.md) governs the social route.
A simulated link is a test input only.

## Home library — development preview, 2026-12-21

| Area | Implemented in source | Still to establish |
| --- | --- | --- |
| Recipe intake | Share sheet, caption, screenshot, website and To review | Real source payloads, timing and accuracy on iPhone |
| Library | Photo grid, linked components, ingredient search, new drink and personal versions | Owner review on hardware and manual VoiceOver use |
| Home logging | One name or repeat, opt-in guidance, shared Capture, Sip and Review | Live role-by-role post visibility using disposable accounts |
| Sync | Local atomic save, private media and old-writer compatibility contract | Hosted compatibility and deployment before enabling distribution |

The [preview and its switches](HOME_RECIPES_IMPLEMENTATION.md) supersede
earlier Home screen descriptions only for the enabled route.

## Native design review — local candidate

[Surface coverage](audits/native-redesign-2026-12-12/COVERAGE.md) distinguishes
the current local evidence from earlier device and distribution records below.
Widget and extension UI compiled in Debug. Isolated SwiftUI hosts cover
the two widget sizes, Apple Maps input states, destination review and a
local queue failure. Simulator URL launches cover shortcut destinations
and the guest gate. The installed SE widgets opened Cafe and Home from
the Home Screen. A blank item from the system share sheet exercised
Search, keyboard dismissal and Cancel on both phones and iPad. Live
search, shared-container delivery and a signed-in retry remain separate
acceptance steps.

Local tests cover reminder and session details, simultaneous notices,
tab bounds, contrast, reselection and Journal labels. With three notices,
both phones and iPad switched to Journal and stayed there after a simulated
reminder retry. Account restoration, actual delivery and physical VoiceOver
navigation remain separate checks.

First launch, sign-in, password recovery, profile setup, guest merge and
first-sip guidance use live text. The separate goal tour remains a Debug
preview. Both phones and iPad exercised field edges, Next, disabled
submission, local password mismatch and cancellation with a synthetic
account. Identity providers, password recovery mail, profile changes and
account adoption still require authenticated acceptance.

Profile, editing, Favorite Spots and sharing use adaptive layouts. Simulator
coverage includes blocked and incoming states, cancellation, local artwork,
pending and failed Favorite Spots and unavailable links. Confirmed profile
mutations, live links and external handoff still require separate acceptance.
The Taste Passport audience remains independent of sip audiences.

Home setup, independent recipes, linked preparation and private makes were
exercised locally. Attachment disclosures, a comparison and post states use
isolated review fixtures. Live saves, shared-version access and cross-device
sync need authenticated acceptance.

Local Home checks also cover Quick log through a private receipt, Journal,
My make, Back and Done on both phones and iPad. A separate fixture changes
the available workspace. The missing make offers no content or sharing
action and leaves no attempt draft. This does not exercise a real account
transition.

Local review covers Map and cafe search, discarded and confirmed tag
choices, recipe source restrictions and independent recipe permissions.
Phone checks include a failed cafe search, retry and a typed place at
maximum text size. They also cover keyboard entry in the details sheet,
return from a cancelled cafe choice and a custom sip criterion that
survives closing and reopening the editor.
An isolated presentation test covers reactions, recommendations and
blocked accounts with synthetic responses. Live search, delivery and
relationship changes require separate acceptance.

The launch check covered Light and Dark on both phones and both iPad
orientations. All three devices opened a single local Elsewhere entry
with a required setting, no setting score and both audiences Private.
Preview checks cover a confirmed Private save, mixed recovery results
and a partially checked queue. They do not perform server reconciliation.

For added cafe sips the signed-in service uses the visit audience.
Review, first-save consent, the receipt and sharing preview warn about
that rule. Local fixtures cover a missing receipt audience, a mismatch
in either direction and pending work. The linked function definitions
match the repository. Live publication, setup and audience changes
remain untested. See the
[privacy decision](audits/native-redesign-2026-12-12/README.md#additional-cafe-sip-audience).

The Cafe interruption check uses a local photo set on the first launch
only. Both phones and iPad restored the three photos, chosen cover and
audiences through two interruptions and one confirmed local retry. Real
session recovery and a remote upload are outside the fixture.

Archive, On This Sip, reflection layout and share artwork have fixture coverage
on compact and large phones and iPad. An unavailable anniversary returns to
Journal. Live bookmark persistence and external sharing are unverified.

Weekly Pour preserves the Sunday boundary, owner checks and counts-only
projection. All 13 focused UI journeys passed on each of three Simulators.
The failure and retry fixtures do not verify live media access.

People and Activity keep existing invitation, routing and badge policies.
Local acceptance covers invitation cancellation and failed creation with
no client, mixed-inbox read state, retry and unavailable reminders.

Simulator checks covered a cancelled local edit and separate caption
and private note values after reopening a saved visit. Both edit forms
were exercised with a delayed response, repeated Save taps, failure and
retry. This did not edit a server post.

All three Simulators cycled the audience choices at maximum text size,
restored the original setting and opened the distance menu without
altering its selection. Settings and safety presentation have local
cancellation, failure and accessibility checks. The current controls are Reminders and Friend activity.
The earlier pace and pause interface below is historical. A separate
local host exercised reviewer and content owner forms, including missing
photos, conflicts and unconfirmed decisions. Notification delivery, cloud
access, actual reviewer permissions and decision writes remain unverified.

An isolated list editor exercised the existing limits, all four
visibility descriptions, cancellation, delayed responses, failed public
creation and retry. A separate transfer test used synthetic collaborators
with accepted, pending and missing identities. Live ownership changes,
public access and duplicate prevention require service acceptance.

A list with a note also shows its saved audience. A simulated Friends
edit returning Private showed the requested and saved choices. A
read-only comparison matched four list function definitions to the
local migrations. The existing two-step update can return Private for
Friends and Invited only. Resolving the publication contract is separate
work. No account update or live public access test was performed.

The public list host exercised guest actions, follow, copy, failed and
confirmed cafe saves, posting, report and deletion controls, and Reload
after a confirmed change. Delayed reads were released after Follow and
after the newer comment refresh. Local checks cover an older read
arriving after a failed action, a missing list during or after Follow
and guest guidance during an outage. Shared lists received missing details,
an explicit empty array and an invitation without item access. Opening
a transfer confirmation, cancelling it, then recovering from a local
failure used no remote calls. No account was used to send an invitation,
comment or report.

On all three Simulators, declining location left manual search available.
The largest-text layout exposed the ratings key, full map error, Retry
and the recommendation list. No location permission was granted.
An isolated host exercised delayed, missing, denied, offline and revoked
media. It also checked a viewer change and a late response. The app
tests check the visible Journal crop and a single failure label.
Protected service access remains unverified.

The Journal, Log a Sip, Feed, detail and editor changes use the existing
audiences and storage. The Map and Saved changes preserve location,
list roles and cafe-state contracts. Evidence for signed-in list services
is limited to source and catalog review. Simulator checks covered central
Add after a receipt,
explicit recovery of a second sip and the Journal label on an interrupted
completion. The repeated local save left one visit. Remote idempotency and
prior release gates remain separate.

## Mugsy reminders — candidate with launch gates

Mugsy consent, pace/pause controls, native invitations and cards, a versioned copy
catalog and rich-notification fallback extend the current app. The backend candidate
coordinates optional reflection, casual friend summaries and nearby reminders
through one attention policy. Its completion definition includes private Home
memories and excludes drafts and failed saves. Production deployment, real APNs
receipt, external pilot acceptance and measured retention remain distinct gates.
[Implementation and evidence](MUGSY_REMINDERS.md).

## The Weekly Pour — implemented in source

Journal's Week in review uses the October 31 native design direction and current
Mugsy artwork. Owner-bound completed weeks, adaptive chapters, quiet/one-sip
states, recorded highlights/repeats, archive selection and an explicit share
preview are implemented. Sharing exports dates and aggregate counts only;
private memories require deliberate inclusion. Monthly/yearly reflections keep
their current routes. Notification delivery and TestFlight acceptance remain
separate. [Contracts and verification](WEEKLY_POUR.md).

## Shared profile compatibility — backend production-configured

The current iOS model accepts missing coordinates in a top cafe. Migration
`20260928153756_tolerate_unlocated_profile_cafes.sql` omits only unlocated
entries from the optional v4 top-cafe summary for existing clients. The
affected user's profile, published post, and dedicated cafe list remain
authorized. The focused database and native decoding checks passed, the
data-less QA branch passed 66/66 hosted SQL contracts, and the production
authenticated profile read returns one public Mugshot and one cafe in stats.
Production is at 183 migrations; the iOS model change is source-only, not
TestFlight-accepted.

## Cafe publication recovery — production-configured

The repository includes migration `20260924153000_repair_cafe_insert_returning.sql`
for the production cafe `INSERT ... RETURNING` RLS failure that left a tester's
Mugshot in protected local recovery. The exact submitter-return and
cross-account-hidden cases pass hermetically and in the complete 66-contract
hosted suite. Repository and production are aligned at 181 migrations. A
rolled-back production check using the affected account's authorization context
passed, the protected production data baseline was unchanged, and the paid QA
branch was deleted. TestFlight 0.5.3 (8) is unchanged.

## Home Sip V3 — implemented in source

The central Home choice now remains in the production Log a Sip composer with a
setup-first guided route and a visible two-surface quick log. It reuses the Cafe
Sip reflection, Review Mugshot, publication recovery, and completion spine while
adding method-aware setup/guidance, actual-versus-target changes, private-save-
first results, recipes, clean repeat, next-time notes, comparison, and history.

The method registry covers the full coffee, matcha, hojicha, tea, component,
complete-drink, and custom catalog with original Mugshot vector icons. The
existing Home workspace/backend contract remains additive and account-scoped;
no new production migration was required. Generic app/test compilation passes.
On iOS 27.0, all 30 focused Home workspace tests, setup-first central routing,
and the two-surface unrated/photo-free Quick Log save pass. Broader guided and
accessibility coverage, owner physical-device acceptance, and TestFlight
acceptance are tracked as separate gates; iOS 26.3 is not a fallback.
[Exact V3 decision](HOME_SIP_V3_AMENDMENT_2026-09-18.md).


## Native Home and Recipes — production-configured; central Add enabled in source

Independent recipes, private attempts, quick logging, flexible preparation,
linked components, discovery/adaptation, improvement history, and optional
sharing are implemented through the complete planned loop. All 65 hosted SQL
contracts, real isolated Auth/API/Storage transport, the connected Simulator
journeys, and the largest Dynamic Type route pass.

The disposable 177-migration branch was deleted after acceptance. The Home
contract remains deployed through migration 177 with preservation evidence
unchanged; the shared production head is now repository-aligned at migration 182.
The native flag defaults on with an explicit stored-off rollback, all 22 focused
Home tests pass, and the signed candidate is installed and launched on the
owner's iPhone. Owner hands-on and TestFlight acceptance remain separate gates.
[Exact implementation status](HOME_RECIPES_IMPLEMENTATION.md).

Current source routes central Add > Log a Sip > Home into the unified quick log.
Existing Home data and Journal collections remain intact. TestFlight 0.5.3 (8)
still contains its historical placeholder; replacement distribution is not
implied by the enabled development candidate.

## Explicit profile identity setup — 2026-09-14

The next candidate distinguishes temporary collision-safe signup usernames from
explicitly chosen public handles. Accounts that still match the exact legacy
placeholder formula return to required setup without being renamed. The handle
field starts empty, failed setup-state checks cannot silently bypass the gate,
and a final optional step offers the existing up-to-three Favorite Spots editor.
Intentional handles, profile content, and permanent link aliases are preserved.
Production migrations 172–173 are configured: all 18 usernames retain the same
fingerprint and eight exact placeholders require a choice. Full-static and the
focused profile contract pass. The signed Debug build compiled, installed, and
launched on Joe's connected iPhone; interaction with the reopened setup path
remains owner acceptance.

## Current moderation amendment — 2026-09-14

Production now uses synchronous server-side blocked-term validation for shared text
and report-driven human moderation for photos and other shared content. OpenAI
provider execution is removed, its worker endpoint returns 410, its schedule is
retired, and its five server configuration secrets are removed. Migration history
is 170. Existing reporting, retry deduplication, block enforcement, operator alerts,
review decisions and appeals remain. The five initial English rules target explicit
threats, exploitation and slurs; they are a narrow blocklist, not semantic analysis
or a guarantee of App Review approval. Private journal text remains excluded.

The transition preserves prior provider evidence in sealed receipts, retains actual
flags and human restrictions, and labels technical waits `reactive_policy_transition`,
not a successful photo screening. Original posts, photos, audience selections,
profile hides, blocks and all 72 checked data tables were unchanged by the cutover.
Amanda's historical Friends Matcha post remains public under the separately approved
restoration policy. Two missing photo references are preserved; this change does
not recreate missing files.

The native profile grid now offers long-press **Hide from my profile** on authored
and tagged posts, with Undo after a successful save. Tagged posts also retain
Remove my tag in that menu. The inline tagged-card ellipsis is removed. Hiding is
profile-specific and does not delete a post or alter another person's profile.
The existing detail control remains an additional route to show a hidden post.

Verification: isolated local/reactive SQL contract passed (validation rollback,
Private withdrawal, real-decision preservation, no dispatch, protected rules);
historical profile visibility contract passed; four human-review media tests passed;
Debug iPhone compilation passed. Production verification reports 143 sharing-allowed records, zero pending/service
issues and zero Private-post jobs; the original human review event is preserved.
The dev build was installed and launched on Joe’s iPhone (0.5.3 build 6); long-press
interaction awaits owner acceptance. Public disclosure builds passed. No TestFlight or App Store submission.

## Earlier implementation evidence (superseded for moderation)

The sections below document earlier repair work. Their descriptions of active
OpenAI screening are historical; the amendment above is the current behavior.


# Mugshot feature status matrix

> Current repair: [Repair and sharing status](REPAIR_SHARING_STATUS.md) supersedes
> the earlier delivery and acceptance statements below for moderation, Friends
> publication, profile sharing and the reported native bugs. Those earlier
> checkpoints remain evidence of the previous candidate, not this repair's acceptance.


Sprint 1 source adds readable `/profile/username` links, permanently reserved
handle aliases, and anonymous recipient pages in the companion PWA. The
unavailable Journal Passport entry and onboarding promotion are removed; the
companion marketing site removes current-feature promises. Local
handle contracts and synthetic browser checks pass; these changes are not yet
production deployed or accepted on an installed app. Current delivery evidence
is tracked in [Sprint 1 delivery](SPRINT_1_TRACKER.md).

Status vocabulary follows [the documentation policy](DOCUMENTATION_POLICY.md).

Sprint 1 implementation is tracked in [Sprint 1 delivery](SPRINT_1_TRACKER.md).
Its source changes supersede the legacy default-on profile behavior below;
production and TestFlight retain their separately recorded deployment states.

| Area | Status | Current evidence | Remaining gate |
| --- | --- | --- | --- |
| Auth and session restore | Implemented, locally verified | Supabase Auth, callback queue, account-checked session restoration | Signed-build provider regression pass when auth configuration changes |
| Profile and public identity | Latest source physically launched; profile contract production-configured | Compact 112-point banner, foam-white tappable stats dock, compact sparse-profile metadata with no Taste overlap card, fully visible reason-first Favorite Spot categories plus custom descriptor entry, stable Cafes scrolling, Mugshots/cafes/existing-map/tagged tabs, no redundant profile-map ratings legend, tagged hide/remove controls, default-on Friends plus Everyone profile publication, owner opt-out to Everyone-only, strict Private exclusion, sealed mutations, owner export, and fixed Story/Post profile snapshots carrying marketing copy plus the canonical active link. Snapshot media is newest-first and resolves durable private-Storage references before rendering. Profile setup now requires an explicitly chosen username for exact generated-placeholder accounts, rejects unchanged placeholders from older clients, and offers an optional Favorite Spots step. Production migrations 172–173, focused contracts, full-static, and signed connected-iPhone build/install/launch pass | Owner interaction with the reopened setup path; replacement TestFlight acceptance remains separate |
| Guided sip composer | Enabled Home candidate launched on signed device; build 8 remains distributed | Cafe and Elsewhere retain the guided composer. Central Add > Home now opens the unified quick log, while Journal > Home exposes My makes / Recipes. The signed development candidate compiled, installed, and launched on Joe's iPhone; build 8 retains the historical placeholder | Owner hands-on acceptance of enabled Home; separately authorized replacement TestFlight |
| Home Workbench | Implemented, production-configured | Recipe templates, planned/actual brews, bag media, reuse, journal projection; live migrations and protected-data fingerprints verified | Feedback-driven product acceptance |
| Native Home and Recipes | Production-configured; enabled candidate launched on signed device | Unified Coffee/Component/Drink/Blank recipes, guided preparation, resumable batches, linked immutable versions, repeat/comparison, adaptation, private sync/media, and explicit sharing remain implemented. The Home contract is deployed through migration 177 and preservation evidence matched; the shared production head is 182. Central Add now enters the real quick log in current source; the signed development candidate compiled, installed, and launched on Joe's iPhone. Distributed TestFlight build 8 retains its historical placeholder | Owner hands-on acceptance; replacement TestFlight remains a separate explicit gate |
| Feed and visit detail | Development candidate | Friends title menu, portrait posts, separate ratings, compact caption spacing and one collapsible journal layout across owner and social routes | Device review including private owner notes |
| Activity → Shared | Development candidate | Received and Sent use existing recommendations. The original post keeps its audience. There are no read receipts or push alerts | Check across devices with visible and revoked posts |
| [Linked orders](LINKED_ORDERS.md) | Contracts deployed, hosted QA verified | Group invitations, existing post selection, Log a Sip, retry and unlink, separate cafe rating visibility | Real-device testing with friends and owner review |
| Journal and reflection | Implemented in development | Compact recent cards, photo calendar by default in See all, dated list, private search, existing reflection, draft and Archive routes | Owner review with personal history and Home recipes |
| Map and cafe discovery | QA follow-up locally verified | MapKit search, saved state, cafe detail/discovery, conservative read-time stitching across equivalent provider IDs, combined visit/media projection, viewer-visible Mugshots, and remote resolution for HTTP plus private-Storage references; focused identity/snapshot/classifier tests and replacement build/install/launch pass | Tiny Nook and Cafe Details runtime acceptance; no production row mutation |
| Saved and cafe lists | Implemented, locally verified | Separate filters for Favorites, Want to Try and All Cafes, live counts, search, private lists and collaboration lifecycle | Owner checks with a personal library and multi-account TestFlight feedback |
| Friends and profiles | Option 1 People redesign physically launched; `people_v2` production-configured | Requests-first hierarchy, device-local one-person Messages invitation, share/QR, horizontal reasoned suggestions, friends/sent lists, search, durable invite links, and explicit suggestion opt-outs. `people_v2` adds mutual, shared-context, and recent visible interaction signals. Production verification preserved existing user/request/friend-edge counts and returned live v2 reasons. The exact source built, installed, and launched as `co.mugshot.app.dev`; no phone-number matching or SMS provider is used | Connected-iPhone hands-on interaction acceptance and separately authorized replacement TestFlight |
| Safety and moderation | Existing reports/blocks locally verified; Sprint 1 screening backend implemented locally | Revision-bound queue, worker, shared-content projection checks and native status/review screens; see [Sprint 1 delivery](SPRINT_1_TRACKER.md) | Reviewer/report runtime acceptance, scheduler activation, full-surface audit, isolated replay and production acceptance remain |
| In-app Activity | Implemented, locally verified, partially physically accepted | Events, unread count, pagination, read state, durable deep links with source attribution, account-bound push refresh, authoritative badge updates; real sandbox likes appeared unread, marked authoritatively read, and routed correctly. The direct-store fix cleared Activity and Feed immediately on signed hardware without relaunch | Complete the remaining signed notification lifecycle matrix |
| Remote push | V3 production-configured; one sandbox background delivery physically accepted | APNs worker v3, credentials, topics, queue, compatible v2/v3 backend, typed client environments, canonical minute job; a normal like completed one sandbox send on the first attempt and appeared in signed-device Activity | Visually accept foreground/background alerts and app-icon badge, terminated notification tap, category suppression, sign-out, and the production device matrix |
| Notification preferences | Implemented and physically verified for the master switch | Activity education and iOS authorization passed; master off removed the sandbox registration, restore recreated it, and in-app Activity remained available | Category opt-out plus delivery suppression evidence |
| Widgets and share extension | Implemented, locally verified | App-group data, widgets, pending place import and share routes | Release regression gate when extension contracts change |
| Public links | Implemented and production evidence recorded | Public Mugshot/profile/list routes and associated domains; Profile sharing packages a recipient-visible newest-first snapshot, resolves viewer-authorized Storage media for artwork, and includes a branded link preview plus canonical active URL; Simulator native handoff and latest-grid parity passed | Preserve audience/revocation guarantees through replacement TestFlight |
| Nearby cafe reminders | Implemented, device-sensitive | Local notifications, region monitoring, and shared notification authorization reconciliation | Physical regression pass |
| Account export/deletion | Backend trust gate accepted on data-less QA; production at 182 migrations | Export manifest, step-up deletion, direct-worker cleanup, private media removal and repeat acknowledgement passed hosted; receipt timestamp repair deployed with preservation checks | Apple provider revocation and signed-client acceptance remain separate |
| Analytics | Implemented for core journeys, notification lifecycle, and People discovery | Pinned PostHog SDK; People events use typed sources/outcomes and count buckets only, with no queries, contact data, social IDs, or invitation secrets; first-friend attribution is stored server-side on authoritative acceptance. The People backend is production-configured | Verify delivery/cohort coverage during hands-on and replacement-build rollout; monitor opt-outs, failures, and tester noise |
| Documentation | Living baseline merged | PR #46; canonical index, change log, policy and automated checks | Keep current in every PR |
| TestFlight | 0.5.3 (8) uploaded, processed, and `Testing` | Exact `e07cb5f` source passed focused iOS 27 Simulator journeys, the signed connected-iPhone build/install/launch gate, Release archive, and export. App Store Connect published the battery-focused testing notes and assigned Mugshot Team plus Alpha Friends with automatic tester notifications enabled. No App Store release was submitted | Keep reports open until hands-on build-8 acceptance; complete the remaining production notification matrix |

## Notification sprint priority

1. Complete foreground alert, background alert/icon badge, terminated-tap,
   category suppression, and sign-out checks.
2. Collect hands-on acceptance from TestFlight 0.5.3 (8) and keep unresolved
   reports open until their replacement-build behavior is accepted.


Sprint 1 recipe access correction (2026-09-13): raw recipe recipient reads now
apply owner/sender live-account, suspension, profile-screening and block checks
used by projection. Private recipe contents remain excluded from screening.
Implemented locally; production deployment and remote acceptance are pending.

Sprint 1 report review correction (2026-09-13): owner-level enforcement retains
a server-evidence lookup after reported content deletion. Hiding absent content
and reviewing one's own content remain rejected. Implemented locally; remote
acceptance and production deployment are pending.

## Sprint 1 protected-media follow-up (2026-09-13)

The current unshipped source resolves own-project legacy profile and visit media
through 60-second viewer-authorized Storage signatures. Native avatar, banner,
and visit-photo components discard images when account/foreground scope changes
and refresh protected media authorization every 55 seconds. Signed downloads use
an ephemeral uncached path; profile share artwork also avoids persistent caching.
This supersedes earlier media-loading implementation descriptions only. Bucket
policy migration and service-role author/visit/bucket provenance checks are now
implemented and locally tested. Remaining consumers, full remote integration,
and consolidated runtime acceptance are still open; production buckets have not
been changed. See [Sprint 1 tracker](SPRINT_1_TRACKER.md).

The protected-media compatibility follow-up now includes PWA user-image loading
and public cafe-list HTML. Local web media/account/visibility/postcard tests and
anonymous-signing denial tests pass. This is source/local evidence; live
Storage/CORS, remaining native direct-image consumers and rollout acceptance are
still open. Public cafe-list responses now use no-store caching.

Native direct-image consumer inventory is now closed in source: Log a Sip
companion avatars use the protected loader, and anonymous Mugshot projection
requests use an ephemeral uncached session. Generic Debug compilation passes.
Marketing share response headers now preserve JSON/image formats and prevent
shared caching; local marketing verification passes. These updates do not prove
live Storage/CORS, rendered acceptance, or production rollout.
