---
document_type: living
status: current
last_verified: 2026-11-30
---

# Mugsy smart reminders

This edition expands the reviewed message bank and selects relevant occasion
copy inside the existing attention policy. It changes product behavior, native
packaging, backend contracts, private operational state and release operations.
The [reminder contract](MUGSY_REMINDERS.md) remains authoritative for consent,
completion, fatigue, account ownership, routing and the shadow launch gate.

## Message bank and character

The canonical [version-two bank](../supabase/functions/_shared/mugsy-copy-v2.json)
contains **500 logging messages plus eight retained reflection messages**.
Each logging message has an authored title/body, lifecycle family, required
facts, destination, semantic angle, theme, approved pose and exact asset.
Occasion copy also references a reviewed calendar occurrence. The native app,
notification extension and backend consume the same versioned definitions.
The [version-one bank](../supabase/functions/_shared/mugsy-copy-v1.json) remains
unchanged for older installations and historical notification resolution.

The bank includes everyday memories, welcoming return invitations, Home notes,
photo-led memories, familiar favorites, first/second memories and 70 occasion
messages. Inventory size does not grant eligibility: photo/repeat families remain
dormant in automatic scheduling until reliable factual contracts support them.
Established users have a substantially larger general return pool. Occasion
overlays currently belong to eligible return invitations; they do not invent a
first/second-memory or Home fact.

Titles carry the gentle joke; bodies explain a useful invitation. Copy stays
conditional about drinks, never demands a purchase or more consumption, and
contains no guilt, streak loss, fake urgency or invented social activity.
Existing Mugsy poses supply the matching camera, journal, celebration, cozy,
tasting, tea/matcha and welcome character context. Identity art is reused from
the [approved catalog](brand/identity/README.md).

## Frequency and novelty

- At most **two logging/nearby reminders per rolling 168 hours**, within the
  existing shared ceiling of three optional notifications; Light permits one.
- A holiday substitutes copy for a genuinely eligible logging opportunity. It
  never adds an opportunity, raises a cap or resets an inactivity episode.
- Preserve 48-hour optional spacing, quiet hours, local-day limits, recent-save
  suppression, active/composing suppression and direct-social collision rules.
- Preserve at least seven days between logging attempts and the two-attempt
  inactivity sunset. A notification open does not count as a saved memory.
- Version-two logging selection excludes exact templates used during the prior
  90 days and semantic angles used during the prior 30 days. The eight reflection
  templates retain their existing 28-day rotation. Exhaustion quietly skips.
- Retries retain the selected occurrence and copy. A retry cannot switch to a
  newly eligible holiday, artwork or message.

The larger bank is a ceiling on creative inventory, not a sending target. Novelty
uses minimized private scheduling history, within the existing 90-day operational
retention boundary. Message IDs, raw copy, precise locale and occurrence IDs do
not enter analytics properties.

## Calendar and relevance

The sourced [calendar](../supabase/functions/_shared/mugsy-occasions-v1.json)
records reviewed date rules and regional scope. Dates use the actual occasion,
not a shifted public-holiday day off.

| Occasion | Date | Initial scope |
| --- | --- | --- |
| New Year's Day | January 1 | Global Gregorian calendar |
| Valentine's Day | February 14 | US |
| International Tea Day | May 21 | Global |
| World Chocolate Day | July 7 | Global |
| National Coffee Day | September 29 | US |
| International Coffee Day | October 1 | Global |
| National Chocolate Day | October 28 | US |
| Halloween | October 31 | US |
| Thanksgiving | Fourth Thursday in November | US |
| New Year's Eve | December 31 | Global Gregorian calendar |

Regional eligibility uses the selected installation's explicitly reported locale
region. A timezone never establishes country. Unknown region excludes regional
occasions; unknown/invalid timezone quietly skips date-sensitive selection.
Regional scope indicates supported copy, not an inference about religion,
citizenship, residence or whether someone celebrates. Holiday bodies remain
inviting and conditional.

Selection uses the account's validated local date and revalidates immediately
before dispatch. Occasion copy expires at the end of that local date, including
DST and travel boundaries. It cannot become a stale next-day push. Separate
coffee occasions still compete with spacing, angle cooldown and the same quota.
Every source URL and review date is recorded in the calendar for later updates.

## Compatibility, privacy and transport

Updated installations register capability two through an authenticated,
owner-bound RPC. The existing capability-one path remains compatible when the
new RPC is unavailable. This registration does not change reminder consent.
Version-two catalog selection is capability-gated; old installations retain the
version-one catalog and artwork protocol.

Version-two rich pushes retain route-envelope version one and use
`copy_version: 2` with `artwork_version: 3`. The extension validates the exact
bundled template/asset combination, expiry and envelope before attaching an
allowlisted bundled PNG. Unsupported or malformed enrichment retains useful
plain text. Activity uses the persisted chosen copy/artwork metadata so its row
matches the push rather than choosing a new message on open.

Only the worker can claim or finalize delivery. The server independently checks
the reviewed copy allowlist, consent revision, owner, timing, novelty, device
capability, lifecycle facts and calendar validity. Atomic account reservation,
fenced leases, conservative ambiguous-provider handling, token ownership checks
and pause cancellation remain in force. Private operational tables expose no
anonymous or unrestricted authenticated reads.

The selection engine is deterministic and uses reviewed copy. This release does
not train an ML model or generate live user-facing notification text. Future
learning may rank eligible approved message styles after sufficient exposure and
completion evidence; policy limits stay outside that optimizer. The existing
account holdout and completion-based evaluation remain unchanged. Existing
PostHog events do not yet provide creative-version-two attribution; the private
operational report and snapshots identify this catalog. Future learning requires
explicit bounded creative-version measurement before any model is enabled.

## Owner testing and release state

The development-only **Mugsy Reminder Studio** provides the bundled bank, search,
artwork and explicit calendar-date previews without fabricating Activity rows or
sending backend requests. Fixture dates are labeled previews. An explicit local
preview action is diagnostic and does not establish remote APNs receipt. The
normal Settings surface retains exactly Reminders and Friend activity. The
existing static Journal card remains unchanged; this bank powers capability-two
pushes, their accepted Activity rows and the development Studio.

Implementation, focused local contracts, Simulator presentation, production
deployment and physical installation are reported separately in the release
evidence below. The November 25 shadow clock must remain unchanged. Its December 2 review
does not establish seven days of observation for this new catalog; record the
new deployment separately and inspect its shadow decisions before expansion. No automatic
pilot/live promotion or TestFlight distribution is part of this update.

### Release evidence

- Native source `3e34ad1`: **40 cases pass**, comprising 16 XCTest methods and
  24 Swift Testing cases. The focused Foundation package independently passes
  seven catalog/calendar/cache cases. The immutable cache prevents Activity rows
  from rereading and revalidating all 508 entries during every render.
- Backend: **100 disposable SQL checks**, **31 PostgreSQL checks using three
  real connections**, and **17 focused worker/selection tests** pass. The broader
  repository Deno type/unit and hermetic SQL checks pass; final formatting and
  fast static rechecks resolve the initial formatter/ASCII-literal failures.
- Final fast repository checks: **11 pass, zero failures**. Brand, immutable
  Mugsy identity, documentation and diff checks pass. Two independent source
  reviews found no unresolved blocking security issues.
- Signed development **0.5.3 (27)** installs in place on the owner's iPhone. App
  and all three extensions report build 27. Both app and service extension
  bundle the final bank hash
  `e2b939a7e25a1de16b4b0a51cdb3e8004b9551d34bc9e9856d01b99fd71d97f7`.
  Xcode optimizes packaged PNG encoding; all 18 rendered images match approved
  source pixels exactly. Source PNGs and identity geometry remain unchanged.
- [Native captures](design/mugsy-smart-reminders-2026-11-30/README.md) establish
  the safe Simulator bank/filter/artwork presentation. Apple initially blocked
  launch while the phone was locked. After the owner unlocked it, the normal app
  launched, registered capability two with its reported US region/Eastern
  timezone, and the standalone Studio launched. Physical owner acceptance and
  remote v2 APNs receipt remain separate.
- Hosted migration **20261130195351_mugsy_smart_copy_v2** and **deliver-mugsy v4**
  deployed November 30 at 2:53 PM Eastern. All ten hosted worker source files
  match the prepared source. The hosted migration has SHA-256
  `6fbbd7f5db16ddeec9a986cd00e3707c88d4cbd901968162a88054afeeedeb98`;
  the local filename is aligned with hosted history without changing SQL bytes.
  The renamed fixture passes all 100 SQL checks again.
- Production contains 500 logging templates, eight reflection templates, ten
  occasions and 18 art mappings. Claims/revalidation/completion are worker-only;
  capability registration is owner-only. Anonymous worker POST returns 401.
  Security advisors show no added notices.
- The scheduled version-four worker returned HTTP 200 with zero claimed, accepted
  or ambiguous sends and zero receipt failures. There are no qualifying production
  opportunities in that observation; this is health evidence, not retention or
  holiday-selection effectiveness. Control and consent fingerprints remain
  unchanged, with 133 visits, 982 Activity events, one earlier diagnostic budget
  charge and zero ordinary engagement accepts.
- All 52 pre-install app-support files remain present: 51 byte-identical and one
  semantically identical after normalizing an unordered ingredient-ID array.
  No other data changes were observed. Installed-app inspection independently
  confirms development 0.5.3 (27).
- Normal delivery remains SHADOW with its original November 25 timestamp and
  empty pilot allowlist. The new catalog's observation begins with this deployment;
  review at least seven days of its decisions before expansion (earliest
  **December 7 at 2:53 PM Eastern**). No automatic promotion is configured. No
  new APNs diagnostic or ordinary engagement push was sent for this edition.
  TestFlight remains a separate explicit release gate.

The previous build-26 owner acceptance remains historical evidence for the
version-one logging notification, not acceptance of this expanded catalog.
