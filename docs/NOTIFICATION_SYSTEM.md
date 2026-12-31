---
document_type: living
status: current
last_verified: 2026-12-31
---

## TestFlight update reminder — 2026-12-31

After [0.5.3 (9) became available](TESTFLIGHT_UPLOAD_HANDOFF.md), the owner
approved a separate, one-time service alert for the six active production iOS
registrations with push enabled. Registration does not include the installed
build. The alert accounted for testers who had already updated.

> **Mugshot update available ☕**
>
> Seeing “Beta Has Expired”? Open TestFlight and tap Update next to Mugshot. Already updated? You're all set!

The temporary sender checked the six device and account pairs, token ownership
and current push preferences before sending. The alert included no badge,
Activity entry or deep link. Users need to open TestFlight to update.

APNs accepted the first three alerts and rejected the fourth with HTTP 429
(`TooManyProviderTokenUpdates`). The sender excluded the accepted devices
and reused one provider token for the rejected request and the two unsent
alerts. Six distinct notification IDs received HTTP 200, with no unresolved
attempts. The delivery deadline was January 1, 2027 at 22:26 UTC. APNs
acceptance does not confirm display, taps or installation.

The temporary function was removed. All 24 pre-existing functions retained
their previous versions. No standing broadcast endpoint or schedule was added.

## Native inbox presentation — 2026-12-12

Activity places its relative time and unread dot below each message. Its
accessibility label includes read status, source for reminders, title,
message and time. The 44-point Mugsy or actor image stays vertically centered.
Remove tag and Review cafe list are separate from opening the message.
The same read, pagination, account, badge and destination handlers remain
in place. Retry on an initially unavailable inbox restores unread choices
in the local fixture. A missing reminder still offers Journal.

## Native preference presentation — 2026-12-12

The notification shortcut still opens the inline Settings group. Both switch
labels can activate their respective groups. A load failure announces
unavailability. Retry uses the existing coordinator and confirmed revision.
The local fixture injected a failure, verified the other choice stayed
unchanged and retried successfully. It requested no device permission and
sent no push. See [surface coverage](audits/native-redesign-2026-12-12/COVERAGE.md).

## Smart logging copy and occasions — November 30

Production migration `20261130195351_mugsy_smart_copy_v2` and deliver-mugsy v4
are deployed in SHADOW. Development 0.5.3 (27) is installed and launched on the
owner iPhone with Studio open and data preserved. [Verification and release
evidence](MUGSY_SMART_REMINDERS.md#release-evidence) records exact boundaries.

The [smart reminder contract](MUGSY_SMART_REMINDERS.md) extends the existing
pipeline with 500 reviewed logging messages, a sourced ten-occasion calendar,
longer logging-copy novelty, capability-two selection and matching per-template
rich artwork. Calendar copy competes inside an already eligible logging slot.
The account's two-logging/nearby-per-168-hours ceiling and existing inactivity
sunset remain authoritative. Chosen copy/artwork metadata is persisted so the
Activity row matches its push. Version-one transport and the owner-preview
acceptance below remain historical compatibility evidence.

## Rich Mugsy pushes and owner preview — 2026-11-30

Activity vertically centers its 44-point Mugsy/profile artwork against the complete
message height. The same Foundation family-to-asset policy now backs Activity,
the native copy validator and the notification extension. The reviewed 32-template
registry keeps its text, IDs, eligibility and routing; its artwork matches the
current themed looks.

New remote payloads retain route version 1 and add `artwork_version: 2`.
The extension bundles eleven approved PNGs, including the prior Beans image for
in-flight legacy payloads. Missing artwork markers retain the exact legacy
mapping; unknown versions, template mismatches, paths, malformed/expired or
ambiguous envelopes preserve the original text. The native thumbnail uses an
alpha-derived square containing the complete character plus a small margin.
The source PNG and expanded native attachment are unchanged. No sound/badge or
Time Sensitive treatment is added. Apple controls the native collapsed/expanded
layout; this does not replace the app icon or create custom animated banners.

Existing legacy Weekly Pour and On This Day pushes gain the same notebook/heart
artwork while keeping their reflection envelope and original routes. A fenced
revalidation wrapper supplies the occurrence's authoritative 90-day route expiry.
Against an older backend, enrichment quietly stays text-only.

The user explicitly requested one real owner-phone test. A separate operator-only
preview grant binds one internal account, exact registered installation/device,
approved second-memory template, nonce hash, preference revision and short expiry.
Only the existing worker secret plus that one-use grant can trigger it; callers
cannot provide a recipient, token or message. Claim consumes the grant before
APNs dispatch, charges the real shared optional budget, and rechecks ownership,
permission evidence, pause, quiet hours, spacing and current activity. Explicit
one-time test consent never enables ongoing Reminders. Provider ambiguity keeps
the charge and cannot trigger a resend. Accepted diagnostics use the normal
owner resolver and genuine Activity history, with no automatic publication.

Diagnostic opportunities are excluded from ordinary claims, expired-lease
recovery, copy rotation, fatigue/episode inference, normal sender-volume reporting
and retention cohorts. The grant/nonce history is private, owner-deletion-aware
and pruned after 90 days. Global SHADOW and its original start remain separate
from this explicitly requested internal test. Deployment, provider acceptance,
hardware display and tap proof are recorded independently at handoff.

Production migration `20261130184337_mugsy_rich_owner_preview_v1` and workers
**deliver-mugsy v3**, **deliver-reflections v10** and **mugsy-owner-preview v1**
are deployed. Read-only before/after checks preserve the control and preference
fingerprints and canonical counts (20 profiles, 133 visits, 982 Activity events).
The existing SHADOW start and empty pilot remain. The one accepted internal
preview is the only real optional charge; ordinary engagement acceptance is zero.
No valid unused preview grant remains, and anonymous preview POST returns 401.

Signed **0.5.3 (26)** from native source `a810fb7` is installed and launched on
the owner iPhone. All 52 app-support files are preserved (51 byte-identical,
one semantically equivalent JSON rewrite). iOS permission and centered Activity
were inspected through Mirroring. The real test's server HTTP response is 200
with provider acceptance true; its accepted diagnostic and owned composer route
appear in genuine Activity history. The operator left it unopened, then the owner
confirmed the notification arrived, looked good, and tapping it opened **Log a Sip**.
That is the intended destination for the tested second-memory invitation. Weekly
Pour and anniversary themes retain their recap/memory destinations. This is real
phone artwork/tap acceptance, without claiming every native presentation state.
Mirroring was closed before owner review when they reported difficulty unlocking.

[Native review and evidence](design/mugsy-rich-push-2026-11-30/README.md) distinguish
31 passing native cases, 76 standalone creative checks, 94 disposable SQL checks,
31 real PostgreSQL concurrency checks and 35 focused Deno tests. The full backend
static command passes 14 checks with an optional parser skipped. No TestFlight
archive/upload, normal engagement launch or retention-effectiveness claim occurred.


## Activity inbox amendment — 2026-11-30

The Feed bell opens one chronological Activity list containing social events and
real reminder history. Mugsy rows use approved static artwork selected by the
reminder family. Both social avatars and Mugsy reserve the same 44-point image
slot; Mugsy uses measured alpha bounds to fill it without stretching or clipping
limbs and props. The visible author subline is removed, keeping the title/body
layout compact; VoiceOver still identifies Mugsy. Existing Reminders and Friend
activity settings remain the only notification switches.

| Reminder theme | Approved Mugsy look |
| --- | --- |
| First memory | Helpful guide |
| Second memory | First-sip celebration |
| Photo capture | Camera companion |
| Repeat memory | Cozy ritual |
| Home memory | Careful builder |
| Weekly Pour | Journal keeper |
| On This Day | Heart keeper |
| Return | Welcome wave |
| Nearby | Map explorer |

Unknown families use Helpful guide. A future system social digest can use Friends
hello; current social summaries retain their underlying friend Activity rows.
The initial build 25 change covered native inbox presentation. The rich-push
amendment above now shares those looks with remote artwork while retaining consent
and ordinary delivery rules. The current
[compact native preview](design/activity-mugsy-themes-2026-11-30/README.md) records
the themed presentation; the earlier gallery below retains the original layout
and behavior-test evidence.

The compact presentation passed Debug Simulator and signed-device compiles, all
ten fast static checks and focused native visual/accessibility-label review.
Native source `a90354f` is installed and launched as development **0.5.3 (25)**
on the owner's connected iPhone. All 52 pre-install Application Support files
remain byte-identical. This confirms installation and launch; visual owner
acceptance and real notification receipt remain separate. No new XCTest run,
backend deployment or TestFlight upload was required for this presentation change.

`list_activity_inbox_v1` merges owner-visible Activity, genuinely APNs-accepted
Mugsy logging/reflection messages, deduplicated sent legacy reflections, and
Nearby notifications acknowledged after successful local OS enqueue. Shadow,
candidate, processing, failed and unknown provider decisions are excluded. A
Nearby budget permit alone never creates an inbox entry. A minimal owner-bound
outbox retains successful OS enqueue acknowledgements across transient failures
and app restarts without resending the notification. Delayed acknowledgements
carry the original grant-window enqueue timestamp and are bounded to 90 days. Social digests do not
duplicate their underlying Activity. Weekly rows retain their exact original
168-hour window; changing preferences stops future delivery without erasing
real history.

`get_activity_inbox_unread_v1` separates total unread inbox items from social
unread counts. The in-app bell reflects genuine unread inbox items; only
authoritative social unread contributes to the app icon badge.
`mark_activity_inbox_read_v1` stores owner-bound reminder read receipts and returns
remaining social unread. Legacy `mark_activity_read_v1` returns rows updated;
the compatibility client now re-reads the actual remaining count instead of
showing an incorrect bell badge. Reading/listing never records a notification tap.
`get_activity_inbox_destination_v1` revalidates the owner and target before opening.

The native store refreshes when the same person reopens the bell, fences stale
reads/refreshes across account changes and read acknowledgements, serializes
writes, and deduplicates pagination by logical inbox key. Foreground reminder
receipts refresh this owner inbox quietly. The four-part cursor includes timestamp,
source UUID and logical key to retain cross-source ties. New calls pin the expected
owner header. The older compatibility RPC transport freezes the verified bearer
so shared SDK session changes cannot retarget a read or mutation to another
account. Malformed or unavailable targets offer a useful Journal destination.

Production migration `20261130164127_activity_reminder_inbox_v1` is installed.
Disposable verification passes 128 SQL cases and 29 real PostgreSQL concurrency
cases. Eight native suites pass 80 tests, including ownership, read races,
foreground handling and durable Nearby retries. All six distinct UI journeys
pass across the retained v3 and v5 result bundles; the full v3/v4 bundles include
failed refresh accessibility cases and are not reported as green. The final fix
removes the inactive overlay from the accessibility tree. The
[native gallery](design/activity-inbox-2026-11-30/index.html) records unaltered
captures from passing cases and precise provenance.

Signed development build **0.5.3 (24)**, native source `fb21885`, was installed
in place and launched on the owner's connected iPhone with the Activity entry
argument. All 51 existing Application Support files remain: 50 byte-identical,
one semantically equal JSON rewrite with unordered completed-ingredient IDs
normalized; one additional file appeared. No uninstall or data reset occurred.
iPhone Mirroring reports **iPhone in Use**, so that launch does not establish a
visual hardware review or real push receipt. This amendment preserves SHADOW,
starts no new Mugsy pushes and performs no TestFlight upload.


## Two-switch settings amendment — 2026-11-30

The current owner-selected UI is exactly two switches inline in existing
Settings: **Reminders** (Mugsy, Weekly Pour, On This Day) and **Friend activity**.
The [current group contract](MUGSY_REMINDERS.md#current-settings-contract--november-30)
supersedes the earlier hub, detail screens, manual pace, timing and pause controls.
The shared optional budget, quiet hours, fatigue policy and secure routing remain
in effect automatically. A Friend activity change cannot disable Reminders.
Legacy reflection consent never automatically opts someone into Mugsy logging;
explicitly enabling Reminders authorizes the bundle. Nearby still needs its prior
location opt-in and an attention permit, with no automatic location enrollment.

Owner-bound `get_notification_groups_v1` / `set_notification_group_v1` provide an
atomic, revision-checked and idempotent group boundary. Production migration
`20261130145939_notification_groups_v1` installed these interfaces November 30.
Existing member choices were preserved; new legacy-read rows default push OFF
so registration cannot silently enable Friend activity. The backend remains
SHADOW, begun November 25 at 19:38:23 UTC, with an empty pilot allowlist and zero
live Mugsy charges. Current native/hardware evidence is recorded in the runbook.
Production sending and TestFlight remain separate gates.

The earlier Save/Light/relaunch acceptance remains evidence for the prior UI.
The automated pause runner remained blocked by Apple LocalAuthentication even
after unlock on November 30; unlocking alone is not the outstanding solution.

## Mugsy shared attention amendment — 2026-11-25

The new separately consented Mugsy implementation, coordinated optional budgets,
completion signals, precise routes, reviewed copy and static-art extension are
specified in [Mugsy reminders](MUGSY_REMINDERS.md). That record supersedes older
source descriptions for this candidate and distinguishes deployment/acceptance.
The owner authorized the backend rollout and seven-day shadow period on November
25. The Mugsy schema and worker v2 are deployed. SHADOW started at 19:38:23 UTC
(2:38 PM Eastern), with authenticated zero-send and automatic cron proof in
[Mugsy reminders](MUGSY_REMINDERS.md#backend-rollout--november-25). New sending
remains disabled. Existing production social and reflection schedules remain as
inventoried; schema deployment is not notification receipt or launch acceptance.
The legacy notify-friends-on-new-visit handler was verified deployed as no-delivery
HTTP 410 version 22 on November 25, superseding the older retirement-pending note.

Owner follow-up on 2026-09-14 confirmed reminder settings persist after Save.
The client now exposes Save in the navigation bar and marks unsaved changes;
delivery still requires explicit saving. No reminder backend change is involved.

# Mugshot notification system

## One-time National Coffee Day alpha nudge — 2026-09-29

The owner approved a one-time greeting to alpha installations with an active
production APNs registration and `notification_preferences.push_enabled = true`.
The exact alert was **Happy National Coffee Day ☕** / **Mugsy says today’s cup
deserves a moment. Open Mugshot and publish a Sip.** No client build, Activity
event, badge, or deep link was added. No notification-tap acceptance was run;
the generic alert carries no route into the composer.

A read-only production audience check found six eligible devices across six
accounts. The isolated temporary Edge sender passed a Deno type check, two
focused eligibility/date/copy tests, a server dry run of six, and an invalid
device-token probe that returned APNs `BadDeviceToken` after authenticating the
provider. It then submitted exactly one alert per eligible device. APNs returned
HTTP 200 for all six requests, with no failed or uncertain attempts. APNs
expiration was September 30 at 04:00 UTC (midnight Eastern); acceptance by APNs
alone does not prove display or tap. After the send, the owner supplied a
lock-screen screenshot showing the exact alert on one production iPhone at
11:53 EDT on September 29. That physically verifies display on this device
only; display on the remaining five devices and notification-tap behavior are
unverified. The personal lock-screen image is not committed to the repository.

The temporary function and both temporary operator/admin secrets were deleted
after sending, and their absence was checked. The source is retained outside
the deployable functions directory at
`supabase/one-off/national-coffee-day-2026/`; the token-free attempt receipt is
kept in ignored local `.codex/national-coffee-day-2026-receipt.json`. There is no
standing broadcast endpoint. The existing permission screen describes Activity
pushes, so future engagement campaigns need a distinct opt-in and durable
campaign delivery controls before a broader rollout.

## Reflection reminder extension — 2026-09-14

On this day and Weekly reflection reminders are separate from social Activity
events and unread badges. Both are opt-in. Existing stored Boolean preferences
remain delivery-inactive until the owner explicitly saves the new settings with
an IANA timezone and destination-capability version. On this day evaluates at
10 AM local time only when an owned completed Mugshot exists on that month and
day in a prior year. Weekly reflection evaluates Sundays at 6 PM local time only
when the owner completed at least one Mugshot during the preceding seven days.

Private tables own occurrence deduplication and per-installation delivery
receipts. A five-minute cron dispatcher claims bounded work through the same
secret-authenticated worker boundary and APNs transport as Activity. The worker
uses deterministic collapse identifiers, six-hour anniversary expiration and
four-hour weekly expiration. It rechecks the preference, master push setting,
account, target ownership, current eligibility, compatible registration and the
server rollback switch before sending. Opt-out cancels queued work; account and
device deletion cascade through reminder state. Migration `20260914191634`
created the switch off. Follow-up migration `20260914204700` bounds the
deterministic APNs collapse identifier to `reflection:<occurrence UUID>`, which
is 47 bytes and remains below Apple's 64-byte limit. Production enabled the
switch after the scheduled worker and APNs configuration passed their health
checks; zero preferences were delivery-active and both private queue tables were
empty at that boundary.

The payload is account-bound and routes to the selected owned memory or Journal.
Its lock-screen title and body are generic, contain no caption, journal text,
cafe name or photo, and do not include a badge. Older clients and installations
that have not reported destination capability are ineligible. Simulator tests
can prove routing and payload construction but cannot prove APNs receipt.

Production has one active `mugshot-reflection-delivery-v1` five-minute cron job
and `deliver-reflections` reports its APNs transport configured. This deployment
does not activate legacy stored preferences. The first post-redeploy scheduled
response at 2026-09-14 20:40 UTC was HTTP 200, protocol version 1, with zero
enqueued, claimed, sent, failed or cancelled items; the private queue remained
empty. Actual reminder receipt on hardware and production notification-tap
acceptance remain pending.

> Current repair: [Repair and sharing status](REPAIR_SHARING_STATUS.md) supersedes
> the earlier delivery and acceptance statements below for moderation, Friends
> publication, profile sharing and the reported native bugs. Those earlier
> checkpoints remain evidence of the previous candidate, not this repair's acceptance.


Regression candidate: actor/action copy is reconstructed at authorized retrieval
and push claim/final revalidation. Historical rows and read states remain intact;
no historical pushes are resent. Bodies contain no comment or private journal
excerpts. Retired `moderation:service:` events are excluded from consumer Activity
and delivery while audit records remain stored. Actionable report alerts retain
their existing operator authorization. See [delivery checklist](REGRESSION_REPAIR_STATUS.md).

Read-only production inspection on 2026-09-13 found the obsolete
`notify-friends-on-new-visit` version 8 still deployed. The old trigger was
removed by migration `20260722030904`, and current native/PWA source has no
caller. Its handler nevertheless accepts caller-supplied author/visibility
fields and uses server credentials for its old delivery path. Sprint 1 now
contains a no-delivery HTTP 410 replacement. It is not yet deployed; retirement
is required alongside the current screened notification release.

## Current state

In-app Activity, notification preferences, caller-bound device registration,
the durable delivery queue, and the `deliver-activity` Edge Function are
implemented. Production APNs credentials, the badge-aware v3 contracts, worker
version 6, and the canonical one-minute schedule are live. The 2026-08-24
release restored the schedule after read-only inventory found the previously
recorded job absent.
The archived 0.5.3 (4) app is signed with `aps-environment=production`; source
is currently 0.5.3 (5). Source build 5 now includes the badge-aware iOS v3
lifecycle, signed sandbox Debug path, and production Release environment
selection. It has passed a generic Debug app/test compile, deterministic tests,
and a focused Simulator runtime gate. Physical acceptance is in progress and is
recorded by layer below.

One real sandbox background delivery has been accepted by APNs and reconciled
into in-app Activity on signed hardware. Foreground alert presentation, a
visually observed background alert and app-icon badge, a notification-tapped
cold launch, and the complete TestFlight production matrix remain acceptance
gates.

## Delivery flow

1. An authoritative social mutation creates `public.activity_events`.
2. Database visibility, moderation, blocking, suspension, and category
   preference checks decide whether a per-device delivery is queued in
   `private.activity_push_deliveries`.
3. A secret-authenticated Edge worker claims fenced leases and revalidates the
   recipient immediately before APNs. V3 revalidation also returns the
   authoritative visible unread count and the installation's badge capability.
4. APNs receives an alert plus an account-bound `mugshot` envelope containing
   the activity event ID, recipient ID, and deep link. Only an installation
   registered as badge-capable receives `aps.badge`; the envelope is unchanged.
5. The app rejects an envelope for any account other than the active confirmed
   owner, requests an account-bound Activity refresh before tap routing, and
   routes valid taps to Activity, a visit, a profile, or cafe lists.
6. Successful Activity refreshes, read actions, tag removal, activation,
   sign-out, and deletion synchronize the app icon to the authoritative visible
   unread count. Cross-device changes converge on activation or the next push.

Activity history does not depend on push. Disabling push or denying iOS
permission never removes in-app Activity.

## Data and security boundaries

- `notification_preferences`, `activity_events`, and `user_devices` are raw
  client-sealed tables accessed through caller-bound RPCs.
- Delivery rows are private and worker RPCs are service-role-only.
- APNs keys and service credentials live outside source control and never enter
  the client, migration text, payload logs, or analytics.
- Only APNs `Unregistered` disables a device. Configuration and transport errors
  affect the delivery and remain retryable or terminal without destroying a
  valid account binding.
- A stale worker cannot finish a newer claim because completion requires the
  delivery ID, claim token, and lease version.

## Versioned backend contract

- `user_devices.supports_badge_sync` is non-null and defaults to `false`.
- `register_user_device_v2(uuid,text,text)` remains executable by authenticated
  clients. A device that has never used v3 therefore receives the original
  badge-free payload.
- `register_user_device_v3(uuid,text,text,boolean)` delegates token validation,
  account checks, churn control, token ownership, and device caps to v2, then
  records the caller installation's badge support without returning its token.
- `revalidate_activity_push_delivery_v2(uuid,uuid,bigint)` remains available to
  the service role during the compatibility window.
- `revalidate_activity_push_delivery_v3(uuid,uuid,bigint)` is service-role-only
  and returns final eligibility, authoritative visible unread count, and badge
  support after the v2 fence passes.
- `get_backend_capabilities_v1()` keeps contract version 1 and adds the Boolean
  `push_badge_sync` flag under schema release
  `2026-08-24-activity-push-badge-v3`.

## Environments

| Build | Bundle/topic | APNs host | Current status |
| --- | --- | --- | --- |
| Simulator | none | none | In-app Activity only; push unavailable by design |
| Physical Debug | `co.mugshot.app.dev` | sandbox | Signed build/install/launch, authorization, active badge-capable v3 registration, opt-out removal/restoration, terminated cold launch, first-attempt background APNs acceptance, unread Activity presentation, mark-one-read authority, and in-app destination routing passed; alert/icon-badge observation, foreground, terminated tap, category suppression, and sign-out remain |
| Release/TestFlight | `co.mugshot.app` | production | Production entitlement and `MUGSHOT_PUSH_CAPABLE` source path implemented; physical delivery acceptance pending |

The client models these values as `ActivityPushEnvironment.sandbox` and
`.production`; it never derives an APNs host or topic from server data.

## Worker scheduling

`20260824163143_activity_delivery_schedule_v3.sql` owns the canonical
`mugshot-activity-delivery-v3` `pg_cron` job. It runs every minute and invokes
`deliver_v3` through `pg_net`. The endpoint and `apikey` value are read at
execution time from the single Vault entries
`mugshot_activity_delivery_worker_url` and
`mugshot_activity_delivery_service_role`; no credential is stored in SQL or the
job command, and disposable QA can target its own worker.

Installation fails closed when either Vault entry, `pg_cron`, or `pg_net` is unavailable,
when more than one delivery job exists, or when the one existing job contains
an embedded credential. At most one safe existing delivery job is adopted and
replaced by the canonical definition. The 2026-08-24 live inventory found no
Activity delivery job or Activity Vault entries, despite the earlier deployment
record; this migration restored the missing durable schedule.

`20260824171405_expire_pre_schedule_activity_backlog.sql` is the one-time live
cutover guard. It cancels only pending delivery attempts older than 15 minutes
with `pre_schedule_backlog_expired`; it does not delete or suppress the
authoritative Activity event. Fresh queued work and any already processing
lease remain untouched.

Production has exactly one active `mugshot-activity-delivery-v3` job. Its first
post-activation evidence at 2026-08-24 17:21 UTC was HTTP 200, protocol version
3, with zero claims after 69 stale attempts were safely expired. All five
pre-v3 production device records defaulted to badge support off.

`supabase/config.toml` sets `deliver-activity.verify_jwt=false` because this is
a service-only endpoint, not a user-JWT endpoint. The function independently
performs a constant-time comparison of the `apikey` header with
`ACTIVITY_DELIVERY_WORKER_SECRET` when configured, falling back to the
branch/project admin key for compatibility. The caller credential and the
admin key used for service-role RPCs are resolved separately, so a dedicated
cron credential does not become a database credential.

Supabase's security advisor reports the authenticated `SECURITY DEFINER` v3
registration RPC. This is intentional: the sealed device table cannot be
written directly, and the function binds the device mutation to `auth.uid()`
through the already hardened v2 contract. The service-only v3 revalidation RPC
is not client-executable.

## User controls

Push has a master toggle and category controls for friend posts, tags,
collaborative lists, likes, comments and mentions, reactions, and friend
requests. Friend-post delivery remains the alpha all-friends experiment.
Per-friend mute is deferred unless feedback demonstrates a concrete need.

Notification authorization is shared with nearby cafe reminders. A permission
change performs one account-checked registration reconciliation; a nearby
reminder may request local notification permission on Simulator without
claiming that remote Activity push is supported there.

## iOS lifecycle boundary

- `BackendCapabilitiesV1` loads at account activation. Missing, malformed, or
  incomplete Activity, preference, registration, or badge capability disables
  remote registration and names the unavailable layer while Activity continues.
- `NotificationAuthorizationProviding`, `RemoteNotificationRegistering`,
  `ActivityDeviceServicing`, `ActivityNotificationClientCreating`, and
  `ActivityBadgeUpdating` isolate Apple and Supabase effects for deterministic
  coordinator tests. The shared coordinator remains the production owner.
- `AccountBoundActivityUpdateSignal` connects accepted foreground pushes and
  taps to the active Activity store. Cold-launch refresh intent remains queued
  until the matching session restores; another account cannot consume it.
- APNs token rotation reuses the installation ID, reclaims ownership through
  v2, and registers through v3 with `supports_badge_sync=true`. Tokens and
  account/content identifiers never enter analytics.

## Failure behavior

- Missing backend capability, permission denial, registration failure, worker
  failure, or APNs failure leaves Activity available.
- Signed-out and cross-account pushes are rejected.
- Offline sign-out clears local presentation immediately and marks ownership
  uncertain until the server confirms cleanup or a later account reclaims the
  installation.
- Blocked, moderated, private, removed, or suspended content is suppressed
  before delivery and checked again before opening.

The client records only coarse education source, permission result,
registration result/environment, preference category/value, Activity open
source, and route outcome. It never records push tokens, actor IDs, visit IDs,
notification content, or deep links.

## Troubleshooting

- Capability missing or malformed: do not register; keep Activity available and
  report backend capability as the unavailable layer.
- Registration rejected: confirm the active account, token format, build APNs
  environment, device cap, and churn bound without logging the token.
- Worker not draining: inspect the single cron job, recent `pg_net` responses,
  Edge Function health, lease/retry counts, and Vault-secret presence.
- `BadDeviceToken`: verify the build entitlement, bundle topic, APNs host, and
  registration environment. Only APNs `Unregistered` retires the device row.
- Badge mismatch: compare v3 capability on the installation with
  `activity_unread_count_v1()` after visibility filtering; never infer the
  count from locally cached Activity rows.

## Acceptance and operations

The complete gate covers foreground, background, terminated launch, deep links,
read state, badge convergence, preference-off, sign-out, token rotation,
blocking, and inaccessible content in sandbox and production. Use normal product
actions between disposable/test accounts; never insert synthetic production
activity rows.

Monitor delivery outcomes, retry volume, disabled devices, registration counts
by environment, category opt-outs, and tester reports. Never monitor message
content, push tokens, social identifiers, or deep-link identifiers.

One signed-device sandbox v3 delivery has been recorded; no TestFlight v3
delivery evidence has been recorded yet. On 2026-08-24, the iOS branch passed
full-static verification 12/0/1; the only
skip was the optional local `pglast` parser. Thirty-four focused
Simulator-hosted tests passed: 12 coordinator lifecycle tests, 15 Activity and
badge/signal tests, and 7 privacy-safe analytics tests. A normal Simulator
build installed and launched, and the deterministic app fixture opened the
Activity surface; the fixture intentionally had no live signed-in session, so
it displayed the account-safe session-change state. Environment tests verify
that Simulator remote push reports signed-device unavailability while in-app
Activity remains available.

The connected iPhone build resolved `co.mugshot.app.dev`, the development
entitlement, and `MUGSHOT_PUSH_SANDBOX`, then failed closed because Apple's
current development profile lacks the Push Notifications capability and
`aps-environment`. No entitlement was removed or bypassed. Push Notifications
was subsequently enabled for the Debug App ID without creating legacy SSL
certificates because Mugshot uses token-based APNs authentication. The
replacement profile was generated with the existing development certificate
and registered iPhone on 2026-08-24. Apple reports it active through 2027-08-24
with App Groups, In-App Purchase, and Push Notifications. The controlled
browser could not persist the downloaded file to the Mac, and Xcode
command-line automatic retrieval failed because no Apple account is configured
in Xcode. After the user downloaded the profile, it was installed in Xcode's
provisioning store. The Debug app target now selects the named profile and
manual development signing only for `iphoneos`, preserving automatic Simulator
signing and the extensions' existing Debug signing. The resulting physical
build embedded profile `7f02017e-3740-4b52-ba42-480fff703cb5`, signed with the
expected development identity, contained `aps-environment=development`, and
installed successfully on Joe's iPhone. Its first remote launch was denied
because the device was locked. After unlocking, Mugshot launched through iPhone
Mirroring with the signed-in session intact. Activity education led to the real
iOS permission prompt; authorization succeeded, the settings surface reported
the device registered, and a privacy-safe aggregate query showed exactly one
active sandbox installation advertising badge sync. Saving master push off
removed that device row without removing in-app Activity. Restoring it created
one fresh active sandbox registration with every category restored true. A
terminate-and-launch cycle restored the account and refreshed that registration.
No token, account identifier, message, visit, or deep link was inspected. No
synthetic production Activity was created. A later normal like from a second
account created one unread event and one sandbox delivery; the minute worker
completed it on the first attempt, and the signed iPhone displayed the unread
item in Activity. Opening that item marked the authoritative unread count zero
and routed to its available destination. The Feed bell retained its stale
count until app activation even though the Activity row and backend were
already read. `codex/activity-unread-badge-sync` makes Feed observe the shared
Activity store directly. Full-static passed 12/0/1, and a second normal like
produced another first-attempt sandbox send on the installed fix. Opening that
item reduced the authoritative unread count to zero; the Activity marker and
Feed bell then cleared immediately without relaunch. Foreground presentation,
visually observed background alert/app-icon badge behavior, terminated
notification tap, category suppression, sign-out, and TestFlight production
acceptance remain. The earlier
backend release replayed all 126 migrations to `20260824171405`, passed all 54
remote SQL contracts, preserved protected product/content fingerprints, activated
worker version 6, and recorded a scheduled protocol-v3 HTTP 200 with no pending
work. Physical registration and one background sandbox delivery are accepted;
the full delivery matrix is not.
