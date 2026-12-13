---
document_type: living
status: current
last_verified: 2026-12-12
---

## Native Settings and Journal presentation — 2026-12-12

The only preference switches are Reminders and Friend activity. The Journal
invitation opens these controls. The memory prompt opens the existing composer.
The card scrolls with the Journal and leaves the Feed header clear. Both
the card and an unavailable destination provide larger action targets.
The local fixture covers appearance, taps and dismissal. Account eligibility,
frequency, push delivery, activation and tap attribution are unchanged.
See [native evidence](audits/native-redesign-2026-12-12/README.md).

## Smart reminder expansion — November 30

The 500-message edition is production-configured in SHADOW and installed as
development 0.5.3 (27) on the owner iPhone. [Current release evidence](MUGSY_SMART_REMINDERS.md#release-evidence)
separates installation/launch from owner and APNs acceptance.

The [smart reminder contract](MUGSY_SMART_REMINDERS.md) describes the new
500-message logging bank, sourced local-date occasions, matching per-template
Mugsy artwork, capability-two compatibility and owner preview experience.
The two-switch Settings surface, shared optional ceiling, **two logging/nearby
reminders per rolling seven days**, inactivity sunset and shadow launch gate
remain in force. Version-one copy and build-26 acceptance below are retained as
dated evidence; they do not establish acceptance of version two.

## Rich push theme amendment — 2026-11-30

The current Activity looks also apply to actual Mugsy and legacy reflection
pushes through versioned, bundled artwork. Activity icons are vertically centered
against the full message height. [Current rich-push and internal-preview contracts](NOTIFICATION_SYSTEM.md#rich-mugsy-pushes-and-owner-preview--2026-11-30)
define the shared mapping, compatibility, text fallback and native thumbnail.

The owner requested one real hardware preview. This is a single-use internal
grant, with a real optional budget charge and normal owner-bound tap/history;
it does not enable engagement delivery, change ongoing consent or promote
SHADOW. Diagnostics remain separate from retention evidence. Native artwork,
provider acceptance and real phone display are distinct checks. The original
December 2, 2:38 PM Eastern seven-day review remains the earliest observation
gate, with no automatic launch or TestFlight authorization.

The rich schema and workers are deployed, and **0.5.3 (26)** is installed and
launched in place on the owner phone. One explicitly requested internal test was
accepted by APNs with an accepted fenced receipt and Activity history. Its real
budget charge is separate from zero ordinary engagement acceptances; SHADOW,
preferences and the pilot allowlist are preserved. The owner confirmed the
notification arrived, looked good and opened Log a Sip, as intended for this
logging invitation. See the
[native review and production evidence](design/mugsy-rich-push-2026-11-30/README.md).


## Activity history amendment — 2026-11-30

Mugsy logging nudges, Weekly Pour, On This Day and confirmed Nearby enqueue
receipts now participate in the existing bell Activity hub alongside social
updates. One list preserves the two-switch Settings contract. The
[notification system contract](NOTIFICATION_SYSTEM.md#activity-inbox-amendment--2026-11-30)
owns provenance, deduplication, read receipts and owner-bound destinations.
Only real accepted reminder history is eligible; shadow decisions are not
presented as sent notifications. Opening the hub or marking all read does not
change `opened_at` or fabricate push-open analytics. An actual composer entry
from this hub is bounded as `activity_inbox`, distinct from a push tap.

Existing shadow timing, consent, shared attention limits and launch gates remain.
The Activity feature adds no delivery worker, new schedule or broadcast sender.
Production migration `20261130164127_activity_reminder_inbox_v1` is installed.
Development build **0.5.3 (24)** from native source `fb21885` is installed and
launched in place on the owner's iPhone, preserving all 51 existing app-support
files. The [current Activity evidence](NOTIFICATION_SYSTEM.md#activity-inbox-amendment--2026-11-30)
and [native review gallery](design/activity-inbox-2026-11-30/index.html) separate
passing Simulator journeys from the remaining visual hardware/push acceptance.
The shadow clock is unchanged; earliest seven-day review remains December 2 at
2:38 PM Eastern, with no automatic promotion.


# Mugsy reminders

## Purpose and release boundary

Help people keep a second drink memory and continue through weeks three and
four. The habit loop is a real memory, an easy next memory, a useful Weekly Pour,
and a kind invitation to return. Messages never ask people to consume more.
Mugsy is cheeky but kind; the current brand kit and immutable identity apply.

The owner authorized backend deployment and seven days of shadow observation
on November 25. Production schema `20261125193209_mugsy_attention_policy` is
installed. The worker is deployed and SHADOW began at **2026-11-25 19:38:23 UTC**
(**2:38 PM Eastern**). New engagement delivery remains disabled.
Existing production social/reflection delivery remains independent until
coordinated rollout. Seven real days of shadow observation, hardware acceptance,
a consenting pilot and an explicit launch decision remain separate gates.
Simulated clock tests do not satisfy elapsed observation. TestFlight is not
authorized by this task.

Read-only inventory on November 25 found 185 production migrations (latest
20261105183000), deliver-activity version 22, deliver-reflections version 9,
active one-minute Activity and five-minute reflection schedules, and the
reflection control enabled. The legacy notify-friends-on-new-visit version 22
is a deployed no-delivery HTTP 410 handler; earlier unretired-endpoint statements
in the notification history are superseded by this inventory. No Mugsy schema
was present during that initial inspection; the deployment record below
supersedes that inventory for Mugsy. This inventory does not prove worker health
or receipt on any device.

## Current settings contract — November 30

The owner replaced the advanced notification screens with exactly two switches
inline in the existing Settings screen:

| Switch | Meaning |
| --- | --- |
| **Reminders** | Mugsy logging nudges, Weekly Pour and On This Day. |
| **Friend activity** | Requests, tags, comments, invitations and grouped friend updates. |

No separate notification hub, reminder detail screen, pace picker, scheduling
controls or pause menu is part of the current product surface. The existing
Settings hierarchy and brand styling remain the entry point. Changing one group
must not change the other group. Friend activity OFF must never disable Reminders.
Each switch shows its confirmed state and handles loading, pending writes and
failure honestly; an unconfirmed request must not appear successfully saved.

Opening Settings preserves existing member consent. Legacy Weekly Pour or On
This Day consent does not grant Mugsy logging consent. An explicit Reminders ON
action opts into the whole reminder bundle; Reminders OFF disables that bundle.
Friend activity ON authorizes only the social group. iOS notification permission
is requested only through an explicit enable action when required, and declining
it does not remove in-app Journal or Activity access. The existing Activity
education card opens these same Settings controls; it cannot grant OS permission
while leaving the app-level Friend activity choice off. When an existing group
is already ON and this installation has never requested iOS permission, Settings
shows a single contextual Allow action; it changes no app-level consent.

Nearby discovery retains its existing location and on-device opt-in boundary.
The Reminders group gates optional Nearby delivery, but enabling it never turns
on Nearby monitoring, requests background location or creates a location opt-in.
A Nearby notification still needs the prior explicit Nearby/location permission,
an eligible on-device match and a shared attention permit.

Timing and fatigue protection are automatic: at most three optional notifications
per rolling 168 hours, at least 48 hours apart, default reminder hours 09:00–19:00
and normal Mugsy time 11:00 in the current device timezone. Weekly Pour remains
Sunday 18:00 and On This Day 10:00 when eligible and inside the daytime window.
These are ceilings and eligibility windows, never a quota or promise of delivery.
Existing routing, privacy, inactivity sunset and shared-budget protections remain.

The owner-scoped `get_notification_groups_v1` and `set_notification_group_v1`
interfaces read and change these groups. A write targets one group and carries
its enabled value, expected revision, stable request UUID and IANA timezone.
The server applies member changes atomically under the authenticated owner,
rejects stale revisions and account mismatches, and returns the confirmed groups.
A retry reuses its request UUID and payload rather than duplicating a change.
A group write cannot enable delivery mode, bypass the shadow gate, alter the
other group's choices or grant system/location permission.

The November 30 UI/RPC amendment is implemented in source. Production migration
`20261130145939_notification_groups_v1.sql` installed the group interfaces at
14:59 UTC. The deployed SQL is byte-identical to reviewed source (`df6d33b`),
SHA-256 `260077ae5e0e24e975646a4614d808fa964b6d6b48ea54de09cf7ce022847a79`.
The source filename follows the actual hosted migration version; no migration
history was rewritten. Phone-build acceptance is recorded separately below.

The backfill preserved all existing Activity category choices, reflection rows,
prior Mugsy consent and rollout-control fields. It initialized 18 group rows:
18 existing Friend activity choices ON, one existing reflection-backed Reminders
choice ON, and zero Mugsy logging opt-ins. Fresh legacy preference rows default
push OFF, preventing startup read order from silently authorizing Friend activity.
The owner facade is authenticated-only; anonymous HTTP invocation returns 401,
private tables have no direct client access, and stale revisions/owner mismatch
are denied by disposable contracts. Advisors report the two intentional
owner-checked authenticated SECURITY DEFINER facades and private RLS tables with
no client policies; there are no new anonymous grants.

A read-only November 30 recheck confirms SHADOW still dates from
**2026-11-25 19:38:23 UTC**, with an empty pilot allowlist and zero live Mugsy
charges. The earliest seven-day review remains December 2 at 19:38:23 UTC.
No pilot/live transition or engagement send follows from this settings change.

In-app invitations and cards retain the approved Mugsy artwork and palette.
Respect dismissal and show at most one reminder card per foreground session.
Cards appear inline in Journal and scroll with its content, keeping Feed clear.
The nine [November 25 native captures](design/mugsy-reminders-2026-11-25/index.html)
remain historical evidence and are not screenshots of these two-switch controls.
The [November 30 native review](design/notification-settings-2026-11-30/index.html)
shows the current inline controls and records fictional-service provenance.

## Attention policy

Mugsy logging, Weekly Pour, On This Day, nearby and grouped casual friend updates
share the account budget. Use at least 48 hours between optional interruptions,
at most one per local day and two logging/nearby nudges per rolling 168 hours.
Recent completed memories suppress logging for 48 hours. Active/composing
sessions suppress optional interruptions; direct social activity suppresses them
for twelve hours. Missing consent, timezone, capability or verified relevance
fails closed. Select one eligible installation for optional pushes.

Priority is requested opportunity, Weekly Pour, On This Day, casual friend
summary, second-memory invitation, return invitation, then nearby. Every priority
must pass the same budget and consent checks. Group casual Activity without
removing its underlying rows. Requests, tags, comments and invitations belong to the
Friend activity switch. Comment bursts on one thread are grouped over fifteen minutes.
Mugsy never creates an unread badge, sound or urgent interruption level.

A first-memory invitation needs explicit consent and 48 hours without a first
save. A second-memory opportunity needs 72 hours after the only completion.
Established users become eligible after five days without another completion.
A never-activated account gets at most one first-memory invitation. At most two
other logging invitations belong to one inactivity episode, at least seven
days apart; opening an app does not reset the episode. Successful completion or
explicit re-enrollment can resume it. Three accepted/uncertain optional sends
without an observed return/completion over 21 days start a thirty-day quiet period.

Weekly Pour uses the existing local Sunday 18:00 endpoint and exact 168-hour
inclusive-start/exclusive-end interval. It requires owned completed content and
an unviewed explicit endpoint. An anniversary needs an actual owned memory.
Expired opportunities are discarded instead of delivered in an outage backlog.

## Completion, privacy and routing

The local completion hook follows an atomic successful Home save. Drafts, failed
saves, guest data, repeated save calls and edits do not become extra memories.
Publication and protected recovery link the canonical visit to the original
Home attempt. A later publication preserves the original completion time.

Deleting a saved private Home attempt queues a durable withdrawal after the
workspace write. Persistent server tombstones prevent delayed device upserts
from restoring that fact; published canonical memories remain independently
owned. Tombstones retain only an ID and withdrawal time until account deletion.

The native owner-scoped outbox contains stable memory IDs, origins, completion
times and optional canonical linkage. It contains no captions, notes, photos,
measurements or coordinates. Seed existing private Home history without fresh
analytics or a new-user invitation. Logging stays ineligible until the baseline
and pending receipts synchronize. An offline save unknown to the server remains
a possible race, so notification copy makes no claim that a person forgot.

Versioned push intents bind recipient, occurrence, destination and expiry.
Every native RPC pins its expected owner in a request header; SQL rejects a
header/auth mismatch during SDK account changes. Completion analytics similarly
checks the identified owner under its lifecycle lock without emitting IDs.
Resolve the occurrence through the authenticated owner service, retain temporary
auth-restoration routes, reject other-account and forged destinations, and check
content access again when opening. Taps open a composer without publishing, a
fresh repeat with old ratings/companions cleared, the owned memory, Activity,
or the originally promised Weekly Pour. Missing content has a useful safe state.

Nearby matching stays on-device. An upgraded client needs a shared attention
permit before adding a local notification; no location coordinates are sent.
Cached permit retries recheck the current installation, preference revision,
pause, master switch and attention policy while retaining their original charge.
No permit/connectivity means in-app discovery. Unattributed old Nearby opt-in is
reset on upgrade rather than assigned to another account; users can explicitly
re-enable it with existing location access. Cancel obsolete local requests
on upgrade/account switch. Known active legacy installations block new Mugsy
coordination; unknown offline legacy schedulers cannot be remotely recalled.
The global cap applies to coordinated installations and server senders.

Detailed decisions are retained for 90 days; persistent minimal consent,
completion/episode and assignment state remain while needed. Account deletion
purges native reminder state, exact owner Nearby keys/OS requests and server-owned
rows through existing cleanup. Existing data export includes the owner-only Mugsy
preference, completion and withdrawal projection when the new backend is present.

## Delivery and creative contracts

Use the existing caller-bound registration, secret-authenticated worker, leased
claim and final revalidation boundaries. Account reservations charge the budget
transactionally. Retries retain the same opportunity and charge. Ambiguous APNs
outcomes and expired processing leases consume a slot and are not blindly retried.
Stable collapse/APNs IDs do not promise exactly-once display.

The new control starts off. Shadow can record decisions without engagement
sends; pilot/live require a completed shadow window and appropriate allowlisting.
Global/category kill switches and a circuit breaker stop unhealthy sending.
Revalidate consent, revision, pause, ownership, device, quiet hours, completion,
visibility and expiry immediately before transport. Only confirmed unregistered
APNs tokens disable an installation; provider configuration failures do not.

The legacy version-one copy file is
[supabase/functions/_shared/mugsy-copy-v1.json](../supabase/functions/_shared/mugsy-copy-v1.json).
Its 32 English messages and 28-day rotation remain compatible with older clients.
The [smart catalog](MUGSY_SMART_REMINDERS.md) adds 500 logging messages plus eight
reflection messages for capability-two installations, with 90-day exact and
30-day angle exclusion for logging; reflections retain 28-day rotation. Factual grouped Activity status
copy is exempt, while its actual underlying Activity records remain deduplicated.
Exhausted or invalid eligible copy means no send. Factual constraints protect
repeat-order, Home, photo, recap and anniversary claims.

Explicit Home preference selects Home-specific return copy and a private Home
composer destination. Photo/repeat families are reviewed and tested in the catalog
but are not automatically selected until reliable eligibility facts exist.

The Notification Service Extension attaches allowlisted approved PNG assets
from the native catalog, with versioned family and per-template validation. It performs no network fetch, accesses no personal
photos and completes its handler once across expiry races. Plain text remains
meaningful when enrichment fails. The development extension signs successfully with its own provisioning. The
production extension profile remains a separate TestFlight release gate.

## Measurement and pre-registered evaluation

Primary metrics are second completion within seven days, new-user completion on
days 15–28 after first completion, and existing-user completion on days 8–28
after assignment. Also report distinct active memory weeks and recap-to-later-save.
Deduplicate private Home and publication in private operational state. App opens
and notification taps are diagnostics.

Assign a stable account-level 20% holdout from new Mugsy logging/comeback pushes.
Requested reminders, safety policy and in-app experiences stay consistent.
Exclude internal/test users and immature cohorts; separate new and established
users. Count qualifying completions with or without a push tap. At this early
cohort size, report raw counts and uncertainty, not a proven retention lift.
Calculate a future sample size for five-percentage-point absolute improvement,
80% power and a two-sided 5% significance level using the observed baseline.

Typed analytics include memory_completed (origin only), mugsy_invitation_viewed,
mugsy_invitation_dismissed, mugsy_card_viewed, mugsy_card_dismissed,
mugsy_route_resolved, mugsy_preferences_saved, mugsy_reminders_paused and
mugsy_synchronization_failed. Mugsy properties allowlist family/outcome/pace and
bound template_version. No user/content/occurrence IDs or raw copy enter custom
properties. Existing analytics authorization and identity/reset rules apply.

Stop the affected sender immediately for a consent, ownership, budget, pause or
reproducible duplicate/route defect. Pause expansion after two matching pilot
complaints, route failures above 1% after 100 taps, or opt-outs two percentage
points above control after each arm reaches 100 observed accounts. Small samples
remain count-based feedback, not fabricated rate precision.

## November 30 verification and phone handoff

- 99 disposable PostgreSQL group checks and 32 real-connection concurrency checks
  passed, including both first-launch startup orders, independent consent,
  effective master OR, legacy OFF enforcement, idempotency, ownership and cached
  Nearby permit revocation. Existing Mugsy (115) and reflection contracts pass.
- 16 native group/service checks passed for owner headers, target-only payloads,
  failure/read-back/retry, stale account completions, CAS and explicit permission.
- Five Simulator UI journeys pass across the focused v2/v3 runs: independent
  switches, failed-save retry, unavailable backend, accessibility XXXL/Reduce
  Motion and actual Journal/Feed placement. XCTest now taps the native trailing
  switch rather than the inert label center. The earlier failed test attempts
  are retained; they are not treated as passing evidence.
- All 14 device-registration checks pass, including confirmed ON and OFF while
  an earlier activation read is suspended. Both new cases reproduced the bug
  before a preference-generation fence prevented the stale overwrite.
- Signed generic iPhone Debug build **0.5.3 (22)** from `d0388be` passed, including
  all three extensions and deep strict signature validation. It was installed
  in place over `co.mugshot.app.dev` after a private Application Support and
  preferences backup; the app was launched directly to existing Settings without
  UI-test/reset arguments. Device inventory independently reports version 0.5.3,
  build 22 and successful launch. All 51 preinstall Application Support files
  remain: 50 are byte-identical and Home workspace JSON is equal after sorting
  its unordered completed-ingredient ID set. No uninstall or data reset occurred.
  A read-only production check records one recent group read and one supported
  sandbox device with its completion baseline acknowledged. Owner choices were
  not toggled during this handoff; physical toggle acceptance and visible push
  receipt remain distinct from installation and Simulator checks.
  Simulator fixtures were never installed on the phone.
- A separate settled Simulator capture confirms the visible Friend activity ON /
  Reminders OFF combination matches the accessibility values. The earlier
  animation-time capture remains preserved as superseded evidence.
- Production consent/control comparison and privilege checks passed; new-row
  push default is false. SHADOW start and all rollout controls are unchanged.

The final setup-entry follow-up is source `790dc57`: Activity opens the same
Settings section, and an existing enabled group can explicitly request iOS
permission on a new installation without changing app-level consent. The new
permission-boundary check passes alongside the other 15 group/service cases.
Signed iPhone Debug **0.5.3 (23)**, including all three extensions and strict
signature validation, passed and replaced build 22 in place. Device inventory
independently verifies build 23 and successful launch directly to Settings.
The final backup retains all 51 pre-update files: 50 byte-identical and the Home
workspace semantically unchanged under its unordered ingredient-ID set. This is
the current installed development build. Hardware toggle/notification acceptance
and TestFlight remain separate gates.

## November 25 verification and acceptance record

These results cover the earlier advanced settings and notification foundation.
They do not establish verification, deployment or hardware acceptance of the
November 30 two-switch amendment.


| Boundary | Evidence |
| --- | --- |
| Backend risk checks | 14 passed, zero failed; optional SQL parser skipped. New migration also executes in disposable PostgreSQL. |
| Policy/privacy SQL | 115 assertions, including account header mismatch, completion deduplication, withdrawal tombstones, cached Nearby permit revocation, shadow/live budgets, cooldowns, grants, and retention cohorts. |
| Real concurrency | 17 checks across separate PostgreSQL connections, including simultaneous claims, pause versus final authorization, withdrawal versus stale upsert, preserved charges and account erasure. |
| APNs/worker | 17 focused Deno checks (new and shared sender), plus cached-only repository worker type checking/tests. |
| Copy/identity | 76 standalone assertions, four native registry/embedded-resource tests, brand and 18-pose immutable-identity validation. |
| Native lifecycle/data | Final focused run: 88 tests in five suites passed; earlier Activity/device-registration and embedded-extension tests also passed. |
| Native UI | Five journeys passed: actual Feed/Journal header, inline card and scrolling regression; consent/Light/pause, failure/retry, unavailable service, accessibility XXXL/Reduce Motion. |
| App build | Generic Debug Simulator compile and signed iPhone 0.5.3 (21), including all three extensions, passed. |
| Native visual evidence | [Nine unaltered captures](design/mugsy-reminders-2026-11-25/index.html), hashes and fictional-service provenance. |
| Phone | Development app 0.5.3 (21) installed in place and launched; real Mugsy settings visually verified through iPhone Mirroring. Feed overlap corrected. Notification receipt/tap and owner acceptance remain pending. |
| Production/TestFlight | Owner-authorized schema deployment is recorded below. New engagement sending remains disabled; no archive, upload or testing-group assignment. |

The initial Swift beta compiler assertion in a test macro was corrected by
binding optional callbacks before invoking them. The initial large-text test
incorrectly expected a lazy offscreen Form switch to already exist; its corrected
journey scrolls to the control and verifies that it and Save remain reachable.
The original test results remain local evidence rather than being rewritten.

Local artifacts are under `/tmp/mugshot-mugsy-*`; owner backup data and credentials
are excluded from Git. The November 25 source branch was `codex/mugsy-reminders`.
The later authorized schema/worker deployment is recorded below. Seven real
shadow days, hardware notification acceptance, a consenting pilot and an explicit
launch decision remain separate gates. The named App Store notification-extension profile is not
created or verified by development signing.

### Initial signed phone handoff — build 20

Build 0.5.3 (20) was compiled from `f0e48659ceeb9ba5ef3a6c6aa234975305ce0660`
and installed over the existing `co.mugshot.app.dev` app. Deep signature validation
passed for the app and all three extensions. `devicectl` independently reports
installed build 20 and successful launch. No uninstall or account reset occurred.

The read-only pre/post inventory retained all 60 existing Application Support
files: 59 are byte-identical and the rewritten Home workspace decodes to exactly
the same JSON value. No legacy preference key was removed. Of 54 legacy keys,
53 are unchanged; the remaining app-data cache only reordered the same saved-cafe
IDs and refreshed two derived cafe statistics. New keys belong to Mugsy's minimized
local scheduling state. Owner backups remain local and excluded from Git.

The initial mirroring attempt reported “iPhone in Use.” After the owner locked
the phone, mirroring connected and revealed a reminder card overlapping the Feed
header. The subsequent Journal placement correction and verification supersede
that layout; this initial install remains data-preservation evidence only.
Hardware notification receipt and owner acceptance remain separate gates.

### November 25 signed phone handoff — build 21

Build 0.5.3 (21) was compiled from source `cded57f` and installed in place.
Deep signature validation passed. The real signed app opened Mugsy settings after
authentication restoration using the navigation-only development argument.
iPhone Mirroring visually confirmed the approved artwork, notification preview,
separate consent and pace controls. At this initial handoff the undeployed backend correctly left
Save and consent editing unavailable; no permission or reminder choice changed.
The app was left open on that screen at the initial handoff.

The build-21 pre/post read-only inventory retains all 60 Application Support
files: 59 byte-identical; the Home workspace differs only in serialization order
of its unordered completed-ingredient IDs. All seven sessions and all remaining
JSON values match. No pre-existing preference key was removed. The only changes
among 58 keys are Mugsy's local state and the ordering of the same 42 saved-cafe
IDs; all other app-cache values match. No uninstall or test-reset argument ran.

The confirmed Feed overlap is corrected by placing the card inside Journal's
scrolling content. A focused production-shell Simulator journey passes header
visibility/actions, card ordering, scrolling and switching back to Feed. Its
three unaltered captures supplement the six earlier settings-service captures.
The initial integration assertions were corrected to distinguish screen titles
from dock labels and static text from interactive header actions. Card
accessibility now contains its children, retaining the individual action IDs.

This is physical settings/layout evidence, not APNs receipt, pause enforcement
on a live backend, owner acceptance or TestFlight acceptance. Those release
gates remain outstanding.

## Backend rollout — November 25

The production migration was applied atomically in OFF mode. Its tracked version
was aligned with the platform-assigned history version `20261125193209`; its SQL
bytes remain identical to the original reviewed migration, SHA-256
`fbd8056361cd009351589647b71b6e5b75dee560313c92a054b2e39f484f7c95`.
Both disposable fixtures follow the deployed filename.

Pre/post verification confirmed the original device fields and both social and
reflection preference inventories unchanged. All eleven new private tables have
RLS and no direct client policies. Anonymous preference execution and ordinary
client access to operator configuration are denied. The existing Activity v22
and Reflection v9 workers retain their RPC signatures and schedules.

The initial worker accepted GET metadata but returned HTTP 503 before request
authorization because its resolver did not recognize a hosted named server key.
The corrected resolver preserves the explicit activity-delivery key preference,
then reuses the established default/named/legacy key helper. It never returns key
values in HTTP diagnostics or logs. The named-key regression was RED first; six
configuration, three shared-key and seven worker tests pass after the fix.

Worker version 2 is active from source `297d0ac`, with the tested key-resolution
fix. GET protocol metadata returns HTTP 200; unauthenticated POST returns HTTP
401. A real authenticated OFF-mode probe returned HTTP 200 with zero claimed,
provider-accepted, accepted or unknown sends and zero receipt failures.

The operator then selected SHADOW at **2026-11-25 19:38:23.335458 UTC**
(**November 25, 2:38 PM America/New_York**). The earliest seven-day review is
**2026-12-02 19:38:23 UTC / December 2, 2:38 PM Eastern**. Time alone does not
activate a pilot or live mode; both still require an explicit decision and
remaining acceptance gates. The pilot allowlist is empty.

The authenticated shadow dispatch returned HTTP 200 at 19:38:29 UTC with one
real opportunity evaluated and zero dispatches. The first opportunity was an
anniversary suppressed for a known legacy installation. The automatic 19:40 UTC
five-minute cron run succeeded; its matching HTTP 200 worker response at
19:40:02 UTC also reports zero sends and zero receipt failures. No live ledger
charge or processing/accepted/unknown Mugsy opportunity exists. A successful
cron SQL row alone is not treated as delivery proof.

The owner phone re-registered capability version 1, America/New_York timezone
and a ready completion baseline, including six minimal private Home signals.
Its existing Mugsy consent remains OFF; no other account was enrolled.

### Real phone controls

The November 25 backend rollout retained installed development build 0.5.3 (21);
no native app code or App Store build was changed by that deployment. After the owner made the
phone available to Mirroring, the real controls displayed an enabled Save action.
An unchanged save reached revision 1. Light pace saved as revision 2 and survived
terminating/relaunching the real app; the owner-scoped server record independently
confirmed Light with consent still OFF. Standard was restored and saved as
revision 3, with no pause or consent change.

A guarded, explicitly opted-in hardware acceptance journey covers Save, pace,
pause, resume and restoration without test fixtures or account reset. Its signed
hardware test bundle compiles. The first runner attempt was blocked before test
execution by Xcode LocalAuthentication/SFAutoUnlock; it is not a passing test.
The successful Save/Light phone journey above used the actual Mirroring UI and
read-only server verification instead. These checks did not enable Mugsy consent.

**Correction — November 30:** the automated pause/resume journey remained blocked
by Apple LocalAuthentication/SFAutoUnlock even after the phone was unlocked.
Unlocking alone did not resolve the runner failure. Hardware pause/resume was
not accepted; the successful manual Save/Light/relaunch evidence above remains
valid for the earlier controls. The new two-switch UI supersedes those controls.

Never-managed legacy social alerts retain their existing behavior during shadow.
Their direct-alert receipts are not yet part of shadow collision accounting, so
that portion of the seven-day model requires coordinated pilot verification.
No full-audience cap or APNs display guarantee applies to legacy installations.
