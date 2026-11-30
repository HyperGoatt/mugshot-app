---
document_type: living
status: current
last_verified: 2026-11-30
---

# Product roadmap — candidate 0.5.3 (28)

Current client checkpoint `ff5fad9` is based on `ad321bb` plus scoped
hardening, with continuation and cafe-resolver repairs pending. Keep **HOLD**
until required evidence and authorization gates close; the parent owns the
final source/package and release verdict. The audience remains Mugshot Team
and Alpha Friends, with all 12 held drafts excluded.

[The disposition ledger](audits/testflight-readiness-2026-11-30/ROADMAP_AND_FEEDBACK.md)
covers 29 current commitments, five feedback-led next items, four deferred
directions, 58 baseline reports and 33 supplemental observations. The live
60-card review overlaps the historical ledger; no unique global report count
or exact TestFlight closure is implied.

## Now: close the concrete release gates

- Fix and verify the reproduced continuation defect: explicitly resuming and
  publishing an additional cafe sip loses the continued-session action.
  Preserve intentional fresh central Add behavior.
- Complete the tested cafe-summary authority repair in its separate PR.
  Authenticated deployed `resolve_cafe_summary` currently returns `42501`.
  Production authorization and deployment remain required; routine audit
  permission does not grant them.
- Finish the five remaining UI failures under triage. Retain the first
  35-case result of 28 passed/seven failed and the GuidedHome/exact Saved Undo
  maintenance closures. Reuse passing unaffected cases; record focused fix
  evidence rather than rewriting the failed batch.
- Retain current native evidence: 623/624 passed with one intentional hosted
  skip; that Home case separately executed and passed on QA. Preserve the
  initial five native maintenance failures and their successful repairs.
- Reuse hosted 66/66, safe Auth/Storage/Home/People/export/deletion probes and
  all 140 PostgreSQL concurrency checks, with their disposable-environment
  boundary. The QA branch was deleted and absence confirmed at 21:14:26 UTC;
  only the main database branch remains.
- Keep migration accounting precise: initial 188 source / 190 deployed;
  proposed repair adds one source migration, giving pending source 189.
  This is not a deployed repair or a reason to rewrite history.
- Complete final candidate package/signing and connected-iPhone build/run/
  interaction. The recovered phone has durable backups of 52 Application
  Support files and one preferences file; candidate build 28 is not installed.
- Finish exact source/integration, required checks, living documentation and
  tester-facing What to Test before the parent finalizes the release verdict.

The reaction glyph has native RED/GREEN in `4d263d5`; import ownership and
Nearby telemetry fixes retain their own evidence. Those passes do not close
the current continuation defect, deployed resolver denial or remaining runtime
gates.

## Preserve independent notification rollout

Settings remains exactly **Reminders** and **Friend activity**. Preserve
explicit consent, truthful confirmed state, shared limits, private routing,
location opt-in and useful in-app Activity.

Mugsy engagement stays SHADOW with an empty pilot. Original policy review is
earliest **December 2, 2:38 PM Eastern**; smart-copy v2 has its own window,
earliest **December 7, 2:53 PM Eastern**. Neither a date nor a compatible beta
installation promotes sending.

## Manual distribution and later acceptance

November 30 ASC evidence still records latest uploaded **0.5.3 (8), Testing**
in Mugshot Team/Alpha Friends, with 14 installs and 16 days remaining.
Candidate **0.5.3 (28)** is separate and undelivered.

Required final client/backend/device/package gates precede a ready-to-upload
claim. Manual distribution then precedes exact processed-TestFlight,
production-APNs and report-level acceptance. Keep baseline reports Open and
supplemental identities/context explicit. No closure follows from source,
backup, aggregate tests or earlier development launch.

Retain the alpha friend-activity experiment and opt-outs. Reconsider volume if
roughly 20% disable all notifications or repeated feedback calls it noisy,
using privacy-safe outcomes.

## Next from tester evidence

- Improve demonstrated search/cafe identity failures.
- Refine Home reuse/comparison from repeated-brew behavior.
- Improve sparse social states while preserving independent Journal value.
- Address measured nonblocking accessibility/performance/reliability findings.
- Consider taste/recommendation changes only with inspectable explanations and
  protected private inputs.

Per-friend controls without noise evidence; commerce/rewards/loyalty;
popularity, follower pressure and consumption streaks; and AI that invents
taste facts or changes/publishes private content without confirmation remain
deferred. All 12 held feature drafts retain their dependencies and acceptance
holds.

## Retained November 24 roadmap snapshot

> The original roadmap below preserves its sequencing and dated evidence.
> Its older 44-report count, numbered verification label, build and migration
> statements are superseded by the November 30 ledger and current feature
> runbooks above. Do not turn a historical acceptance hold into speculative
> new feature scope or close it without its named evidence.

# Product roadmap

## The Weekly Pour

The owner-authorized Week in review direction is now implemented as a native
Journal feature with current Mugsy artwork, data-driven chapters, archive,
quiet/one-sip states and explicit aggregate-only sharing. Local verification,
development-device installation, owner acceptance and TestFlight delivery are
tracked separately in [the feature record](WEEKLY_POUR.md). It adds no push
schedule or production backend changes.

## Home Sip V3 implemented; acceptance is the active gate

The complete find/create → make or quick log → reflect → privately save → improve
→ optionally share loop is implemented in current source. Central Add > Log a
Sip > Home stays inside the production composer and opens setup-first; its visible
quick shortcut contains only Capture and Reflection. Journal > Home retains the
full My makes / Recipes workspace. The catalog now includes coffee, matcha,
hojicha, tea, components, complete drinks, and custom preparations. Existing
Home data, immutable versions, privacy, and Journal collections remain intact.

The next product gate is one consolidated Tier 4 runtime acceptance pass followed
by owner-promoted physical testing. The already-distributed TestFlight 0.5.3 (8)
still contains its historical placeholder; replacement upload remains a separate
explicit authorization and release gate.
[Implementation evidence and rollout requirements](HOME_RECIPES_IMPLEMENTATION.md).

## Now: real notifications and TestFlight learning

- Finish signed-device alert, app-icon badge, terminated-tap, category, and
  sign-out acceptance for the implemented `push_badge_sync` lifecycle. The
  immediate Feed unread-count issue found during the first real delivery is
  fixed and physically verified.
- Physically accept sandbox and production APNs across foreground, background,
  terminated launch, deep links, badges, preferences, sign-out, and account
  changes.
- Keep in-app Activity independent from remote delivery.
- Preserve the alpha all-friends post experiment with category opt-outs; add
  per-friend mute only if feedback establishes a real need.
- Process TestFlight feedback through small, risk-classified fixes and update
  living documentation with each change.
- Complete connected-iPhone runtime acceptance for the locally accepted
  44-report remediation branch, release the additive reaction contract through
  disposable QA before client reliance, and keep every report open until
  replacement-build acceptance.

## Current product foundation

The V3 guided sip loop, Home Workbench, Feed, Map, Saved, Journal, Taste
Passport, friends, collaborative lists, safety, public sharing, ownership,
widgets, and share extension are implemented foundations. Work in these areas is
feedback-driven hardening rather than an assumption that the surface is absent.

## People discovery Option 1 redesign; device acceptance pending

- The selected Option 1 People hub is implemented: requests first, private
  one-contact Messages invitations, share/QR, a horizontal reasoned suggestion
  rail, and friends/sent lists. `people_v2` combines mutual, shared-context, and
  recent visible interaction signals without contact or phone-number matching.
- The client, visual comparison, and hermetic backend contract are locally
  verified. The additive `people_v2` migration is production-configured and its
  live output/defaults plus protected row-count preservation are verified.
  The exact source is installed and launched on the connected iPhone. Remaining
  gates are hands-on interaction acceptance and a separately authorized
  replacement TestFlight.

## Next after notification acceptance

- Improve search and cafe identity when TestFlight evidence identifies concrete
  duplication or discovery failures.
- Refine Home recipe reuse and comparison from real repeated-brew behavior.
- Improve sparse social states while preserving independent Journal value.
- Complete accessibility, performance, and reliability fixes surfaced by the
  distributed build.
- Use cautious Taste Passport and recommendation improvements only when their
  explanations remain inspectable and private inputs remain protected.

## Deferred

- Per-friend push controls without noise evidence.
- Merchant rewards, payments, loyalty, or partnership systems.
- Popularity rankings, follower-pressure mechanics, consumption streaks, or
  notification-open optimization.
- Broad AI inference that invents taste facts, edits private content without
  confirmation, or publishes for a user.

## Go/no-go signals

- Reconsider all-friends push if roughly 20% disable all notifications or
  repeated tester feedback calls it noisy.
- Stop rollout for privacy, account isolation, destructive-flow, data-loss, or
  migration-safety regressions.
- Do not widen distribution until signed-device core journeys and current
  backend gates are green.
