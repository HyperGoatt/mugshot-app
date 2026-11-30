---
document_type: living
status: current
last_verified: 2026-11-30
---

# Product roadmap — final acceptance for candidate 0.5.3 (28)

Current app source is `68a81ebda94cd00d670361ceace7780978853bbc`.
All 35 primary UI mappings have named cumulative passing evidence; this is
not a fresh all-35 GREEN batch. [PR #126](https://github.com/HyperGoatt/mugshot-app/pull/126)
remains **DRAFT/HOLD** for anonymous Journal identification and final physical
acceptance. Exact sources are in the
[candidate manifest](audits/testflight-readiness-2026-11-30/CANDIDATE_MANIFEST.json).

Current-base CI and resolved review conversations remain merge requirements;
exact head status lives on [PR #126](https://github.com/HyperGoatt/mugshot-app/pull/126).

The [disposition ledger](audits/testflight-readiness-2026-11-30/ROADMAP_AND_FEEDBACK.md)
preserves 29 current commitments, five feedback-led next items, four deferred
directions, 58 baseline reports, 33 overlapping observations and all 12 held
feature drafts. The reviewed live 60-card view overlaps those selections;
no global unique-report total or exact TestFlight closure is inferred.

## Now: close the remaining acceptance gates

- Codex identifies one anonymous Journal TextClipped diagnostic at largest
  text/VoiceOver after unlock. It is a P2 hypothesis/acceptance gate with no
  associated element, not an attributed product defect. At current source,
  compact-two is one PASS/one FAIL/two, zero skips: Saved XXXL passes
  23.260 s and Map/Feed/Saved audit stages pass. The earlier anonymous Map
  issue did not recur; current compact remains not GREEN.
- After the pending Mac unlock, verify connection and install the latest
  signed Debug candidate from `a43efc5`. Actual installed build 28 remains
  `727a3ec`; initial durable backup has 54 files. No post-install copy,
  normal launch, preservation comparison or walkthrough is credited yet.
- Record the audit coordinator's final manifest/verdict after acceptance.
  Current-base CI and resolved review conversations remain merge requirements;
  exact head status lives on PR #126. Preserve manual TestFlight authorization
  as a separate subsequent gate.

Final local full-static at `a43efc5` passes 16 checks with zero failures and
one optional pglast skip. Final Release BUILD/PACKAGE at app source passes
all four signatures/App Store profiles, 0.5.3 (28), production APS, expected
groups/links/privacy/source/catalog/18 artwork and known DEBUG flag exclusion.
The latest Debug phone BUILD/PACKAGE also passes, with the same app tree
`e2ef636968ec8cab1a0c504a61f9101c7abedb8c`; it is not installed. No archive,
export, upload or production-APNs acceptance follows from these package checks.

Reuse baseline native 623/624 plus the separately passed hosted case,
recovery 11 methods/23 examples, Build 8 six methods/12 examples, Map Recent,
Elsewhere Private save/relaunch, all five mapped iPad UI passes and iOS 18.6
4/4. Keep methods/examples, conditional keyboard assertions and named source
boundaries distinct. The failed initial primary, focused-final, compact-final
and mixed iPad bundles remain historical evidence.

The approved PR #125 SQL repair remains verified at `20261130220038`,
source 189/deployed 191, intentional extras unchanged, with 26 protected
fingerprints/access/Storage/delivery preserved. Hosted 66/66, safe probes,
hosted Home, PostgreSQL 140 and QA cleanup remain separately recorded.
Independent boundary review is clear through `68a81eb`. Existing Postgrest
and future Swift 6 actor-default warnings remain nonblocking maintenance under
Swift 5.0; feature work is frozen, with no actor refactor or universal bug-free
claim.

## Preserve independent rollout and later acceptance

Settings remains exactly **Reminders** and **Friend activity**. Keep SHADOW,
empty pilot, consent/attention limits and private routing. Original review
is earliest **December 2, 2:38 PM Eastern**; smart-copy v2 earliest
**December 7, 2:53 PM Eastern**. Dates, SQL approval and package passes do
not promote sending or authorize distribution.

Latest November 30 ASC evidence is **0.5.3 (8), Testing** in the existing
Mugshot Team/Alpha Friends groups, with 14 installs/16 days remaining. After
essential local/device gates and repository merge requirements and separate release authorization,
manual distribution precedes exact processed-TestFlight, production-APNs and
report acceptance. Keep baseline reports Open and supplemental identity/context
explicit; those later gates do not create a circular pre-upload requirement.

Retain the alpha friend-activity experiment and opt-outs. Reconsider volume
if roughly 20% disable all notifications or repeated feedback calls it noisy,
using privacy-safe outcomes.

## Next from tester evidence

- Improve demonstrated search/cafe identity failures.
- Refine Home reuse/comparison from repeated-brew behavior.
- Improve sparse social states while preserving independent Journal value.
- Address measured nonblocking accessibility/performance/reliability findings.
- Consider taste/recommendations only with inspectable explanations and
  protected private inputs.

Per-friend controls without noise evidence; commerce/rewards/loyalty;
popularity/follower pressure/consumption streaks; and AI that invents taste
facts or changes/publishes private content without confirmation remain
deferred. All held drafts retain their dependencies and acceptance holds.

The [runtime matrix](audits/testflight-readiness-2026-11-30/RUNTIME_MATRIX.md)
retains seven unconditional legacy UI skips and H01–H08 acceptance gaps.
Native/hosted results and cumulative primary passes do not close those gaps;
installation alone does not prove post-install copy or normal launch.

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
