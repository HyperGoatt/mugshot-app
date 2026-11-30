---
document_type: historical
status: in_progress
audit_date: 2026-11-30
baseline_commit: ad321bb5694da39660e6a88b5e324552637bc45d
---

# Current-main roadmap and TestFlight feedback disposition

The owner selected **harden current main**, release to the existing **Mugshot
Team and Alpha Friends**, and explicitly defer the held feature stack. This
ledger records every roadmap commitment, the 58 original feedback reports,
supplemental live-card observations, and all 12 held pull requests. It does not establish that the release is ready.

The candidate remains **0.5.3 (28)** in
[draft PR #126](https://github.com/HyperGoatt/mugshot-app/pull/126).
Current app source is `68a81ebda94cd00d670361ceace7780978853bbc`.
Final full-static and signed Debug phone build/package use
`a43efc543feb463847dfad050a0fcea3d1918718`, with the same app source tree
`e2ef636968ec8cab1a0c504a61f9101c7abedb8c`. Final Release build/package
use current app source. The [candidate manifest](CANDIDATE_MANIFEST.json)
records exact artifact/source boundaries. **HOLD** remains for anonymous
Journal identification and final physical acceptance.

Current-base CI and resolved review conversations remain merge requirements;
exact head status lives on [PR #126](https://github.com/HyperGoatt/mugshot-app/pull/126).

The approved [PR #125](https://github.com/HyperGoatt/mugshot-app/pull/125) SQL
repair remains verified at actual migration `20261130220038`, merged as
`7fbdb353e9ff4322556104eba1d49160428a3b51`. The
[deployment receipt](RESOLVER_DEPLOYMENT_RECEIPT.json) preserves all 26 protected
fingerprints and access/Storage/delivery boundaries. Current history remains
**189 source / 191 deployed**; intentional extras are unchanged. The user
approved only this SQL repair, with no distribution or Mugsy promotion.

| Current evidence | Actual result | Boundary / remaining gate |
| --- | --- | --- |
| Native baseline/maintenance | 623/624 pass; one intentional hosted skip separately passed as hosted Home | Keep initial failures, reruns and scopes distinct |
| Recovery native | 11 methods/two suites exercise 23 examples, including 13 parameterized mismatches, PASS | Examples are not additional methods; no invented combined total |
| Build 8 compatibility | Six methods/12 examples PASS at `ff2efaa`, corrected fixture `85ec040` | Source-derived old-schema fixtures; no actual owner-phone preservation comparison |
| Primary UI mapping | All 35 mapped cases have named cumulative PASS | Initial 28-pass/seven-fail batch stays failed; not a fresh all-35 GREEN batch |
| Current compact-two | At `68a81eb`: one PASS/one FAIL/two, zero skips; Saved XXXL 23.260 s and Map/Feed/Saved stages PASS | Journal has one anonymous TextClipped issue with no associated element; overall compact remains not GREEN; earlier anonymous Map issue did not recur |
| Journal triage | P2 hypothesis/acceptance gate; owner Codex | Identify at largest text/VoiceOver after unlock; no product defect attribution established |
| Named additional passes | Map Recent 30.480 s, Elsewhere 110.962 s, GuidedCore framework 58.339 s | Same-run native methods/examples overlap the focused bundle; do not aggregate blindly |
| iPad/older OS | All five mapped iPad cases have PASS across checkpoints; iOS 18.6 4/4 | Mixed iPad bundle stays historically failed on a corrected native fixture; 18.6 is not exact 18.5 |
| Retained failed runs | Focused-final at `ff2efaa`: nine PASS/one FAIL; compact-final at `0c1c71`: six PASS/two FAIL/eight | Later passes do not rewrite containing bundles or establish physical/spoken VoiceOver acceptance |
| Final full-static | At `a43efc5`: 16 PASS/zero FAIL/one optional pglast skip | Current-base CI and resolved conversations remain merge requirements; exact head status lives on PR #126 |
| Final signed Release | Current-source BUILD/PACKAGE PASS: all four signatures/App Store profiles, 0.5.3 (28), production APS, expected groups/links/privacy/source/catalog/18 artwork and known DEBUG entry-flag exclusion | Build only; no archive/export/upload, physical or production-APNs acceptance |
| Latest Debug phone | At `a43efc5`: signed BUILD/PACKAGE PASS, same app source tree | Not installed |
| Actual installed phone | Build 28 from `727a3ec`; initial durable backup 54 files | No post-install copy/normal launch/walkthrough credited; Mac locked and user unlock pending |
| Hosted/cleanup | 66/66, safe probes, hosted Home and PostgreSQL 140 PASS; QA deleted | No old disposable branch remains; no new production action here |
| Repository/distribution | PR #126 remains DRAFT/HOLD; latest ASC upload still build 8 | Current-base CI and resolved conversations remain merge requirements; exact head status lives on PR #126; no candidate archive/export/upload/assignment |

The server deployment-record follow-up [PR #127](https://github.com/HyperGoatt/mugshot-app/pull/127)
merged as `f0035792c1b9583df64b19284ba8a45698da12ea` after 37 focused checks
and required Static checks. It aligns the source filename and standalone receipt
with the already approved deployment, with identical SQL bytes and no production
or app change. Client PR #126 remains independently held for acceptance.

## Named closures of the initial seven primary failures

| Primary case | Passing rerun | Duration where supplied |
| --- | --- | --- |
| Onboarding tour | `deterministic-acceptance.xcresult` | 27.259 s |
| CafePulse continuation | `deterministic-acceptance.xcresult` | 255.628 s |
| Home every template | `focused-recovery-green.xcresult` | 168.901 s |
| Criteria handoff | `focused-recovery-green.xcresult` | 55.778 s |
| Journal reminder | `focused-recovery-green.xcresult` | 20.760 s |
| Guided Home | `native-ui-maintenance.xcresult` | 83.947 s |
| Exact Saved Undo | `native-ui-maintenance.xcresult` | 35.828 s |

## Accessibility repairs and remaining evidence

The actual P2 source repairs cover Map legend static grouping, Home hit area/
toolbar progress, Feed decoration/44-point controls/compact explanation and
Journal summary wrapping. Current-source compact-two passes Map, Feed and
Saved stages; its earlier anonymous Map issue did not recur. Retain the
previous failed focused-final and compact-final checkpoints and their specific
findings without carrying the old Map diagnostic forward as current.

One current Journal TextClipped diagnostic has no associated element. It is
triaged as a **P2 hypothesis/acceptance gate**, owned by **Codex**, with no
attributed product defect established. The next action is to identify the
affected text at largest text size and with VoiceOver after unlock. Do not
assume it is the prior summary-wrap defect. The containing compact-two bundle
remains one PASS/one FAIL; spoken VoiceOver and hardware acceptance remain
separate.

The finished Elsewhere route verifies complete authored text, Private default,
optional setting score, save and Journal relaunch. Its Done helper asserts
reachable dismissal only when an onscreen keyboard exists. This does not prove
a hardware-keyboard run exercised the soft keyboard or close exact TestFlight
feedback.

Independent boundary review is clear through `68a81eb` within its stated
scope. The existing deprecated Postgrest initializer and future Swift 6
actor-isolated default parameter remain nonblocking maintenance under
`SWIFT_VERSION=5.0`. Feature scope is frozen; this audit includes no actor
refactor or universal bug-free claim.

Latest November 30 ASC evidence remains **0.5.3 (8), Testing** in Mugshot
Team and Alpha Friends, with 14 installs/16 days remaining. Final local
Release/Debug packages and SQL repair authorization do not authorize
distribution. Exact TestFlight/APNs/report acceptance follows a separately
authorized upload and does not become a circular pre-upload requirement.

The [runtime matrix](RUNTIME_MATRIX.md) retains seven unconditional legacy
UI skips and H01–H08 acceptance gaps. Native/hosted proof and cumulative
primary passes do not close those gaps. Installation alone does not establish
post-install copy, preservation comparison or normal launch.

[Machine-readable ledger](ROADMAP_AND_FEEDBACK.json) preserves original report
fields, exact held branch heads/bases, and the same disposition rows. The
[source feedback ledger](../../TESTFLIGHT_FEEDBACK_LEDGER.md), [roadmap](../../PRODUCT_ROADMAP.md)
and [verification policy](../../VERIFICATION_POLICY.md) supply the prior
decisions and acceptance contract. Historical `IOS_PARITY_ROADMAP.md` and
`SUPABASE_SECURITY_BACKLOG.md` are explicitly superseded; they are not a second
active backlog.

## Roadmap coverage

There are **29 current hardening/acceptance commitments**, **five feedback-led
next items**, and **four deliberately deferred directions**. "Pending" means
missing acceptance evidence or audit work, not a confirmed product defect.
Feature-specific source/local/hardware records never substitute for the final
candidate's identity or exact TestFlight acceptance.

| ID | Commitment | Disposition | Prior evidence / boundary | Required next evidence |
| --- | --- | --- | --- | --- |
| R01 | Weekly Pour story, archive, sparse states and deliberate aggregate sharing | implemented acceptance pending | Historical domain/data/UI verification and build-19 installation; feature interaction on this candidate unaccepted. | Accept exact week/archive interval, caption, private default, explicit count inclusion, owner change and native share. |
| R02 | Home V3 find/create, guided make or quick log, reflect, private save, improve, optional share | implemented acceptance pending | All mapped primary Home cases have passing evidence, including HomeEvery, GuidedHome and criteria handoff. GuidedCore framework audit now passes 58.339 seconds at ff2efaa; old-schema Build 8 compatibility passes six methods/12 examples. | Retain named checkpoint boundaries; close the unattributed compact Journal diagnostic and final physical acceptance without treating synthetic UI as real service/device proof. |
| R03 | Signed-device social push alerts, badges, cold tap and sign-out | partially physically accepted | Historical sandbox delivery/read/bell evidence; full current matrix is not established. | Accept foreground/background/terminated states, badges, route, preference suppression, token/account transitions and inaccessible targets. |
| R04 | Production APNs acceptance from exact TestFlight build | post upload gate | Prior release documentation does not prove this candidate's production receipt or tap. | After separately authorized upload/processing, accept production registration, receipt/tap and badges before treating notifications as TestFlight-accepted. |
| R05 | Keep Activity useful independently from remote delivery | implemented regression gate | Current inbox contracts merge genuine history without presenting shadow decisions as sent. | Test push denied/off/unavailable while in-app Activity remains readable and routable. |
| R06 | Two independent notification groups and honest confirmed state | implemented regression gate | November 30 group schema and two-switch source recorded; historical manual Save evidence applies to earlier UI. | Verify Reminders/Friend activity independence, explicit OS/consent action, stale revision, failure/retry and owner switch. |
| R07 | Shared optional attention budget, Nearby opt-in and inactivity sunset | implemented regression gate | Current contract: optional ceiling, spacing, logging/nearby cap and separate location opt-in. | Reuse hermetic/concurrency coverage; verify no consent escalation, budget bypass, duplicate enqueue or location opt-in. |
| R08 | Original Mugsy SHADOW policy observation and explicit pilot/launch decision | operational hold preserved | SHADOW start November 25 2:38 PM ET; empty pilot and no ordinary engagement accepts recorded. | Review seven actual days no earlier than December 2 2:38 PM ET; retain hardware, consenting pilot and explicit launch gates. |
| R09 | Smart-copy v2 bank, occasions, artwork and independent observation | implemented shadow hold | 500 logging/eight reflection messages; build-27 installation and v4 SHADOW deployment recorded. | Accept v2 compatibility and fallback; observe new catalog decisions for seven days, earliest December 7 2:53 PM ET; no automatic promotion. |
| R10 | Unified Activity reminder history and honest read/open attribution | implemented regression gate | November 30 inbox native, UI, SQL and concurrency evidence; real history only. | Verify pagination ties, read/refresh/account races, badge separation, stale destinations and Nearby acknowledgement retry. |
| R11 | Rich notification artwork with conservative text fallback | implemented acceptance pending | Final signed Release package at 68a81eb verifies the notification catalog and all 18 artwork assets. Historical build-26 one-use v1 receipt/tap remains scoped; exact v2 APNs receipt is separate. | Retain package proof; complete separate malformed/unknown/expired runtime fallback, physical and exact TestFlight APNs acceptance; preserve SHADOW. |
| R12 | Disposition every existing and newly discovered TestFlight report | dispositions complete local primary mapping passes final gates remain | 58 baseline reports and 33 supplemental observations retain dispositions; all 35 mapped primary UI cases have named passing evidence. The reviewed live 60 cards overlap those packages; no report resolution or unique global count is inferred. | Keep original states/history; finish anonymous Journal identification and final physical acceptance, then exact replacement-TestFlight acceptance. Current-base CI and resolved review conversations remain merge requirements; exact head status lives on PR #126. |
| R13 | Expressive reactions and legacy compatibility | neutral like presentation native regression green | Reaction RED checkpoint 8e542e1 reproduced the neutral Like heart/thumb mismatch. Shared presentation policy at 4d263d5 passes the actual neutral and all-selected-kind native assertions; Like/Love/Laugh/Yummy semantics and the coffee total icon are preserved. | Accept rendered Feed/detail neutral and selected glyphs, people/count consistency and failure rollback on the exact candidate; physical and replacement-TestFlight report closure remain separate. |
| R14 | People Option 1 requests, suggestions, invitations, share/QR and friends | implemented acceptance pending | people_v2 production configuration and earlier signed launch recorded. | Accept exact candidate requests/sent/friends, visibility/blocks, opt-out, local one-contact invitation and profile return. |
| R15 | Auth, onboarding, chosen handles, restore and owner isolation | implemented regression gate | Native suite evidence is now 623/624 passed with one intentional hosted skip; that opt-in Home hosted case separately passed on QA. Safe Auth probes pass; final client/device acceptance is still separate. | Retain the initial 618/624 batch and maintenance repair history, then finish exact signed-client account/provider and remaining UI acceptance. |
| R16 | Durable publication, partial media acknowledgement and truthful retry | locally verified primary routes final physical pending | All seven initial primary failures are closed by named reruns; CafePulse continuation passes 255.628 seconds and current Elsewhere private-save/relaunch passes 110.962 seconds. Native recovery boundaries and Build 8 data/media compatibility pass separately. | Preserve fresh central Add and reuse passing checkpoints; finish latest-source physical and post-upload acceptance without claiming an actual owner-data upgrade comparison. |
| R17 | Public sharing, private media, blocks and revocation | implemented regression gate | Current disposable Storage/authorization probes and hosted contracts pass; signed-media/client/share revocation remains a separate runtime boundary. | Accept exact client viewer/owner/blocked/private media behavior and exported share content without treating generic hosted results as every report's acceptance. |
| R18 | Map, cafe identity, personal ratings and Saved | deployed repair verified remaining runtime gates | Cafe resolver deployment is verified. All mapped primary cases have PASS evidence; Map Recent passes 30.480 seconds and all five mapped iPad UI cases pass across runs. Current compact-two Saved XXXL passes 23.260 seconds and Map/Feed/Saved stages pass; the earlier anonymous Map diagnostic did not recur. | Retain failed historical/mixed bundles. No current Map diagnostic is carried forward; finish separate Journal identification and final physical acceptance. Current-base CI and resolved review conversations remain merge requirements; exact head status lives on PR #126. |
| R19 | Feed, Journal, profile and reachable taste surfaces | implemented regression gate | Existing shell, profile and media behavior; preserve reachable current routes and locked decisions. | Accept tabs, pagination/scroll/photo retention, detail/profile return, sparse/error states and correct private content. |
| R20 | Friends, comments, mentions, tags and shared participation | implemented regression gate | Merged social contracts with ordinary tags distinct from participation consent. | Test authorized mutation, cancellation/failure, blocked/unavailable identities and coherent projections. |
| R21 | Saved lists and collaboration lifecycle | implemented regression gate | Implemented local/remote list roles and invitation contracts. | Accept pending/accepted/declined/leave/cancel/owner-unavailable states with disposable identities. |
| R22 | Safety, moderation, export and account/post deletion | implemented regression gate | Safe export/deletion/Auth probes and 66/66 hosted contracts pass; the opt-in Home hosted case separately passed. The disposable QA branch was deleted and absence confirmed at 21:14:26 UTC, with only main database branch remaining. | Retain safe evidence/cleanup receipt; any further destructive test requires a safe disposable target, with final relevant signed-client/provider acceptance separate. |
| R23 | Widgets, share extension and pending imports | implemented regression gate | Late-owner place-import race has scoped RED/fix/GREEN evidence. Final Release package verifies all four products/profiles and expected groups/links at 68a81eb; Pocket Sip remains excluded. | Retain package proof; complete current import/share-extension/widget runtime and physical entry-point checks without treating packaging as OS handoff acceptance. |
| R24 | Privacy-safe analytics and rollout signals | implemented regression gate | Nearby discovery identifier leakage has valid native RED and 12/12 analytics GREEN. Baseline native maintenance is now 623/624 with one intentional hosted skip; essential current UI/device acceptance remains separate. | Retain fixed structural attribution and identifier exclusion; finish current analytics/account-reset and honest read/open runtime checks without claiming production transmission history. |
| R25 | Accessibility, battery, keyboard, scrolling and reliability | unattributed journal acceptance gate physical pending | All 35 primary mappings have cumulative PASS. Current-source compact-two is 1 PASS/1 FAIL/2, zero skips: Saved XXXL 23.260 seconds and Map/Feed/Saved stages PASS; one anonymous Journal TextClipped issue has no associated element. Prior focused-final and compact-final failures remain historical; prior anonymous Map issue did not recur. | Codex identifies the Journal diagnostic at largest text/VoiceOver after unlock, then records applicable acceptance. Treat it as a P2 hypothesis/acceptance gate, not an attributed product defect. Retain separate nonblocking compiler-warning maintenance. |
| R26 | Exact release source and distribution compatibility | current local builds packages pass physical pending | App source 68a81ebda94cd00d670361ceace7780978853bbc; final full-static and signed Debug phone build/package PASS at a43efc543feb463847dfad050a0fcea3d1918718 with app tree e2ef636968ec8cab1a0c504a61f9101c7abedb8c. Final Release BUILD/PACKAGE PASS at app source; installed phone remains 727a3ec. CANDIDATE_MANIFEST.json records exact boundaries. | Install and physically accept the latest candidate after unlock; retain manual TestFlight authorization as a separate gate. Current-base CI and resolved review conversations remain merge requirements; exact head status lives on PR #126. |
| R27 | Current documentation and complete evidence ledger | hold journal and physical acceptance | All 35 primary mappings have named PASS; baseline 623/624 plus separate hosted pass, recovery 11 methods/23 examples and Build 8 six methods/12 examples remain scoped. Final full-static 16/0/1 optional skip, Release and Debug phone packages PASS; compact-two remains 1 PASS/1 FAIL with one unattributed Journal diagnostic. | Preserve ledgers/history; close Journal identification and final physical acceptance, then record the audit-coordinator verdict. Current-base CI and resolved review conversations remain merge requirements; exact head status lives on PR #126. |
| R28 | Manual TestFlight handoff for current private groups | hold journal and physical acceptance | PR #126 remains DRAFT/HOLD. Latest signed Debug build 0.5.3 (28) from a43efc5 is not installed. Actual installed source 727a3ec has an initial 54-file backup but no credited post-install copy/normal launch/walkthrough. Mac remains locked; user unlock is pending. Final local Release build/package PASS is separate from distribution. | Identify the remaining Journal diagnostic and verify latest-source phone preservation/launch/walkthrough after unlock, before separately authorized manual TestFlight handoff. Current-base CI and resolved review conversations remain merge requirements; exact head status lives on PR #126. |
| R29 | Friend-notification experiment and noise evaluation | feedback driven monitoring | Existing all-friends alpha experiment and opt-outs retained. | Review actual disable/noise feedback; reconsider if roughly 20% disable all or reports repeatedly call it noisy. |
| N01 | Search/cafe identity expansion from demonstrated duplication or discovery failures | deferred feedback driven | Current core search/identity regression is in R18. | Promote a concrete tester failure; no speculative feature expansion in this beta. |
| N02 | Home reuse/comparison improvements from repeated-brew behavior | deferred feedback driven | Current Home loop remains R02. | Collect real repeat-use feedback before changing product scope. |
| N03 | Sparse social refinements preserving independent Journal value | deferred feedback driven | Current sparse-state regression is in R19. | Promote a demonstrated friction point after tester feedback. |
| N04 | Additional accessibility/performance/reliability improvements from distributed evidence | deferred feedback driven | Release-critical issues are handled now under R25. | Keep nonblocking measured improvements explicit in the next iteration. |
| N05 | Inspectable private-input-safe taste/recommendation improvements | deferred feedback driven | Preserve current reachable taste behavior under R19. | Require evidence and explicit explainability/privacy scope before expansion. |
| D01 | Per-friend push controls without noise evidence | deliberately deferred | Locked current roadmap defers this. | Reconsider only with concrete notification-noise evidence. |
| D02 | Merchant rewards, payments, loyalty and partnerships | deliberately deferred | Locked current roadmap defers this. | No work in the candidate. |
| D03 | Popularity/follower pressure, consumption streaks and notification-open optimization | deliberately deferred | Locked current roadmap rejects pressure mechanics. | No work in the candidate. |
| D04 | AI that invents taste facts, changes private content or publishes without confirmation | deliberately deferred | Locked current roadmap excludes autonomous content changes. | No work in the candidate; held optional-assistance UI remains deferred separately. |

## Held pull requests and dependency ownership

GitHub's open-PR collection was read on November 30. These **12 open drafts**
retain the `on-hold` label. The dependency graph is
**#96 → #102 → #104 → #105 → #108 → #109 → #110 → #111 → #112**, with the
design-only **#107** branching from #105. **#67** and **#99** are separate held
branches. All remain deliberately deferred and unmerged for this candidate.

Several drafts overlap later merged/backend work. A historical draft remaining
open does not make that same behavior absent from main. Conversely, build-18
or held-stack test evidence cannot establish that absent Pocket Sip, newer Home
library, optional assistant or premium-polish changes are in main. Merged
Weekly Pour #118 implements the separately selected direction; design-only
#107 is not a required merge for this release.

| PR | Exact head and base | Dependency / preserved hold | Candidate disposition |
| --- | --- | --- | --- |
| [#67: Prepare media compatibility before private Storage cutover](https://github.com/HyperGoatt/mugshot-app/pull/67) | `codex/media-compatibility-bridge` @ `232d01959ac9eadb57af9bdb247fbfa13a8de181`; base `main` @ `5eb47c9a38b943d77bc46bc99bb430df7d90b1be` | main; compatibility release/adoption and authorized Storage cutover. Compatibility acceptance/adoption remains held; do not change bucket visibility. | Deferred; keep draft/unmerged. Historical bridge is not merged by this audit; verify current media compatibility independently. |
| [#96: Launch quality audit and first reliability fixes](https://github.com/HyperGoatt/mugshot-app/pull/96) | `codex/launch-quality-audit` @ `a6f076b81d923fc0f08ea8b24c3ca1de7b815ce0`; base `main` @ `6884afcf1252b647ee51e4f3d9852db0be6d5c6f` | main; wider signed-iPhone and exact-build acceptance. Launch-quality draft is not the current release candidate; trust repairs have separate merged evidence. | Deferred; keep draft/unmerged. Defer draft-specific work; do not reopen already merged backend repair as missing solely from this PR. |
| [#99: Complete Sunday reflection notifications](https://github.com/HyperGoatt/mugshot-app/pull/99) | `codex/sunday-reflection-completion` @ `26eac152c697f952b6650ecb0121a30f89027cfc`; base `main` @ `5cf826343791188e1cfc5d8d1fe5c069af85bad6` | main; isolated hosted QA, backend deployment and APNs tap acceptance. Sunday-reflection branch retains its recorded QA/deployment hold. | Deferred; keep draft/unmerged. Current main has newer Activity/reflection work; compare behavior rather than merging historical overlapping source. |
| [#102: Home Sip V4: unified composer, Recipe Book, and safe preparation sharing](https://github.com/HyperGoatt/mugshot-app/pull/102) | `codex/home-sip-v4` @ `521f532ef3015c47277275ee2b4cd12771bac8be`; base `codex/launch-quality-audit` @ `a6f076b81d923fc0f08ea8b24c3ca1de7b815ce0` | #96 -> Home V4; public-preparation migration and full journey acceptance. Home V4 migration/source and broad runtime/device gates remain held. | Deferred; keep draft/unmerged. Home V3 ships; V4/Recipe Book/public-preparation expansion is excluded. |
| [#104: Polish Mugshot interactions, save receipts, and coffee-fill refresh](https://github.com/HyperGoatt/mugshot-app/pull/104) | `codex/signature-polish-sprint` @ `769f3ff167a1467cb05aea901417b979a70ce7b8`; base `codex/home-sip-v4` @ `521f532ef3015c47277275ee2b4cd12771bac8be` | #102 -> signature polish. Uninterrupted device/idle/offscreen, tactile, spoken-accessibility and review acceptance remain recorded. | Deferred; keep draft/unmerged. Do not import held interaction changes merely to harden main. |
| [#105: Finish account-safe publishing and native Mugsy completion feedback](https://github.com/HyperGoatt/mugshot-app/pull/105) | `codex/sip-publication-reliability` @ `6162017d2d82d11e840221ac5c9216f817a6368f`; base `codex/signature-polish-sprint` @ `769f3ff167a1467cb05aea901417b979a70ce7b8` | #104 (and #102) -> publication/completion polish. Parent holds remain; original success and synthetic motion evidence are not main acceptance. | Deferred; keep draft/unmerged. Main's merged publication fixes are audited separately; held completion redesign remains excluded. |
| [#107: Design The Weekly Pour native recap for owner approval](https://github.com/HyperGoatt/mugshot-app/pull/107) | `codex/weekly-pour-design` @ `2fa49b2c9b3e20b6fb88a14940bef8ececc691c5`; base `codex/sip-publication-reliability` @ `6162017d2d82d11e840221ac5c9216f817a6368f` | #105; design approval-only side branch. Keep historical prototype draft and unmerged; no automatic production integration. | Deferred; keep draft/unmerged. Selected Weekly Pour direction was implemented separately in merged #118; this draft is not a missing release feature. |
| [#108: Add optional Luna assistance with reviewed inputs and independent core flows](https://github.com/HyperGoatt/mugshot-app/pull/108) | `codex/luna-assistance` @ `390e7701bce2d13d265c3cddffefe6af8a6f389d`; base `codex/sip-publication-reliability` @ `6162017d2d82d11e840221ac5c9216f817a6368f` | #105 -> optional assistance; parent Home V4 holds. Backend activation is separate from absent client integration and outstanding parent acceptance. | Deferred; keep draft/unmerged. Optional assistant client is excluded; existing backend presence does not promise the UI. |
| [#109: Unify Home recipes, Journal and sip controls](https://github.com/HyperGoatt/mugshot-app/pull/109) | `codex/home-library-flow` @ `a26d06a4034e1b7fc152988da61a797b7d45d8fc`; base `codex/luna-assistance` @ `390e7701bce2d13d265c3cddffefe6af8a6f389d` | #108 -> Home library and controls. Parent and Home V4/TestFlight holds preserved despite prior device evidence. | Deferred; keep draft/unmerged. New Home library/controls are excluded from current main candidate. |
| [#110: Add The Next Sip, Pocket Sip, and the redesigned cafe page](https://github.com/HyperGoatt/mugshot-app/pull/110) | `codex/cafe-next-pocket-sip` @ `1bd91ee3c0c3c1ea321be6c2acca8ae04704e79c`; base `codex/home-library-flow` @ `a26d06a4034e1b7fc152988da61a797b7d45d8fc` | #109 -> cafe redesign, The Next Sip and Pocket Sip. Parent and remaining physical draft/photo journeys remain held. | Deferred; keep draft/unmerged. Pocket Sip, new cafe page and Next Sip are excluded. |
| [#111: Streamline Mugshot Home from recipe to private sip](https://github.com/HyperGoatt/mugshot-app/pull/111) | `codex/home-recipe-to-sip` @ `0c08dcdc87d02b7ac7cab4dbfa07db50c1d7dc6d`; base `codex/cafe-next-pocket-sip` @ `1bd91ee3c0c3c1ea321be6c2acca8ae04704e79c` | #110 -> recipe-to-private-sip and later import/experiment refinements. Parent, physical/provider and exact-build acceptance remain distinct. | Deferred; keep draft/unmerged. Recipe-to-sip redesign and experiments are excluded; prior build16/17 evidence is not candidate proof. |
| [#112: Polish Mugshot recovery, onboarding, and accessibility after Simulator audit](https://github.com/HyperGoatt/mugshot-app/pull/112) | `codex/premium-polish-audit` @ `9ad786d82199a33e0d73b92bfbc3bbad096e81ce`; base `codex/home-recipe-to-sip` @ `0c08dcdc87d02b7ac7cab4dbfa07db50c1d7dc6d` | #111 -> premium polish. Parent plus hosted/provider/widget/spoken-accessibility and physical-flow gaps remain. | Deferred; keep draft/unmerged. Build18 and 42-flow audit evidence do not establish these absent changes on main. |

## Original 58 feedback reports

Every original report's TestFlight state remains **Open**. Supplemental live-card observations below retain their live resolution state;
no resolution action was performed and missing metadata is not inferred. The product disposition in the
original ledger includes accepted, adjusted, rejected, owner-reversed and frozen
requests. This audit preserves those decisions. A report is not closed merely
because a feature is implemented, a development build launches, or a prior
Simulator test passed. Exact replacement-TestFlight behavior acceptance is the
closure gate, after an authorized upload.

The candidate column records the audit work still required. Prior local/physical
columns describe the original report evidence only. In particular, reports
**10, 11 and 13** explicitly retain some manual local acceptance; **49** needs
camera hardware evidence; **51** lacks its originating protected media; **54**
needs the cross-account profile-edit check. Report **53** is tested against the
current two-switch contract rather than restoring superseded settings screens.

| # | Feedback | Preserved product decision | Prior local / physical evidence | Current candidate disposition | Next evidence; TestFlight remains Open |
| ---: | --- | --- | --- | --- | --- |
| 1 | Show `cafe \| city` only on one line; omit separator when wrapped | Accepted | Local: Passed. Physical: Pending. | Candidate verification pending | Inspect single-line and wrapped cafe/city labels. |
| 2 | Reduce profile banner height | Accepted at 112 points | Local: Passed. Physical: Pending. | Candidate verification pending | Inspect compact profile banner and largest text. |
| 3 | Make Journal a clean compact profile/recent-sips hub | Accepted | Local: Passed. Physical: Pending. | Candidate verification pending | Walk Journal, recent sips and draft recovery. |
| 4 | Consider swapping Journal and Map | Rejected by locked decision; identifier refactor only | Local: Passed. Physical: Pending. | Locked decision retained; regression pending | Preserve Map/Feed/Add/Saved/Journal order; do not implement the rejected swap. |
| 5 | Export Mugsy as vector PDF or AI | PDF accepted; no AI or shipping-asset replacement | Local: Passed. Physical: N/A. | Accepted artifact; no added app scope | Retain accepted PDF/vector deliverable; no new shipping-art replacement. |
| 6 | Remove double-ring close control and launch signed-in users to Feed | Accepted | Local: Passed. Physical: Pending. | Candidate verification pending | Verify one close surface and signed-in Feed default; deep links override. |
| 7 | Nest replies immediately under their parent | Accepted, one level | Local: Passed. Physical: Pending. | Candidate verification pending | Verify one-level reply ordering, pagination and return. |
| 8 | Long-press heart for Like, Love, Laugh, and Yummy | Accepted | Local: Passed. Physical: Pending. | Candidate verification pending | Verify add/change/remove/failure and legacy Likes compatibility. |
| 9 | Remove highlighted post-detail whitespace | Accepted as secondary-content clamp/padding cleanup | Local: Passed. Physical: Pending. | Candidate verification pending | Inspect ordinary/sparse detail without lost content. |
| 10 | Persist More/Most/Less importance | Accepted after Simulator QA: importance persists by account and criterion scope; visit scores remain fresh | Local: Focused passed; manual UI pending. Physical: Pending. | Candidate verification pending | Retest criterion importance by account/context across new sips; scores start fresh. |
| 11 | Edit every Publish summary without navigating back | Adjusted after Simulator QA: keep photos/identity/scores/caption edits; restore inline Audience, Raw note, and Tag people; edit private note by navigating back | Local: Compiled; manual UI pending. Physical: Pending. | Candidate verification pending | Retest compact inline Publish edits and private-note return without data loss. |
| 12 | Keep caption on Publish | Accepted | Local: Passed. Physical: Pending. | Candidate verification pending | Verify caption retained on Publish and relaunch. |
| 13 | Reconcile duplicate cafe/address variants | Accepted; local and remote read projections stitch equivalent normalized addresses without mutating production rows | Local: Focused passed; Tiny Nook UI pending. Physical: Pending. | Candidate verification pending | Accept equivalent cafe IDs, personal counts and media from Map/detail. |
| 14 | Mint/bold/tappable mentions and easy profile friendship flow | Existing safe mention/profile route retained and regression-gated | Local: Passed. Physical: Pending. | Candidate verification pending | Tap structured mentions and eligible profile/friendship routes. |
| 15 | Show one completion check | Accepted | Local: Passed. Physical: Pending. | Candidate verification pending | Verify exactly one completion receipt after confirmed publication. |
| 16 | Add photo delete controls | Accepted with cover-index repair and recovery preservation | Local: Passed. Physical: Pending. | Candidate verification pending | Delete cover/non-cover photos; retain order and interrupted work. |
| 17 | Anchor three-dot menu to the tapped control | Existing native Menu retained; regression-gated | Local: Passed. Physical: Pending. | Candidate verification pending | Open native menu from the intended tapped control. |
| 18 | Keep author at top and fit normal post in one viewport | Accepted | Local: Passed. Physical: Pending. | Candidate verification pending | Inspect author-first ordinary/sparse post layout at large text. |
| 19 | Tap profile picture to open profile | Accepted | Local: Passed. Physical: Pending. | Candidate verification pending | Tap avatar and return to the same Feed state. |
| 20 | Add city/location and `@handle` to share card | Accepted with safe allowlisted fields | Local: Passed. Physical: Pending. | Candidate verification pending | Inspect allowlisted share-card identity/cafe/city fields. |
| 21 | Simplify share hub actions | Rejected by locked decision; no structural change | Local: Passed. Physical: Pending. | Locked decision retained; regression pending | Preserve locked share-hub actions and native handoff. |
| 22 | Correct share-card margins | Accepted as output-safe bounds only | Local: Passed. Physical: Pending. | Candidate verification pending | Inspect existing share-card bounds and margins. |
| 23 | Shared post must open the canonical Mugshot | Existing v2 canonical-link contract retained and regression-gated | Local: Passed. Physical: Pending. | Candidate verification pending | Open canonical links warm/cold; deny Private and revoked/blocked access. |
| 24 | Correct share-card cropping | Accepted without changing format/layout/aspect | Local: Passed. Physical: Pending. | Candidate verification pending | Inspect existing crop/output bounds without redesign. |
| 25 | Show published receipt before customization | Existing accepted receipt retained | Local: Passed. Physical: Pending. | Candidate verification pending | Verify confirmed receipt precedes share customization. |
| 26 | Replace `5 of 5` with completion check | Accepted | Local: Passed. Physical: Pending. | Candidate verification pending | Verify one confirmed completion indicator. |
| 27 | Make Publish preview square | Rejected by locked decision; ratio/cropping unchanged | Local: Passed. Physical: Pending. | Locked decision retained; regression pending | Preserve locked Publish aspect ratio and crop behavior. |
| 28 | Fix wonky composer back/close controls | Accepted as one circular control surface | Local: Passed. Physical: Pending. | Candidate verification pending | Exit/back/resume each composer step without duplicated controls or data loss. |
| 29 | Put journal/caption after criteria reflection | Accepted; private note stays distinct from public caption | Local: Passed. Physical: Pending. | Candidate verification pending | Verify reflection ordering and private-note exclusion from published caption. |
| 30 | Remove unnecessary share popup | Rejected by locked share-flow decision | Local: Passed. Physical: Pending. | Locked decision retained; regression pending | Preserve locked share flow; do not remove an accepted stage. |
| 31 | Smart Collage looks wrong | Frozen for separate redesign; functional regression gate only | Local: Passed. Physical: Pending. | Redesign deferred; regression pending | Keep collage redesign deferred; verify existing export/privacy behavior. |
| 32 | Unknown people appear in tag suggestions | Suggestions remain friend/prior-tag only; explicit search may find eligible accounts | Local: Passed. Physical: Pending. | Candidate verification pending | Verify friend/prior-tag suggestions and deliberate eligible-user search. |
| 33 | Add Map search | Existing MapKit search retained and regression-gated | Local: Passed. Physical: Pending. | Candidate verification pending | Verify Map search, empty/offline response and selected result. |
| 34 | Rename criterion to Body/Smoothness | Existing criterion rename retained; Publish exposes it directly | Local: Passed. Physical: Pending. | Candidate verification pending | Verify Body/Smoothness label through reflection and Publish. |
| 35 | Improve suggested criteria | Existing context-aware suggestions retained and exposed on Publish | Local: Passed. Physical: Pending. | Candidate verification pending | Verify relevant stationary preparation/context criteria. |
| 36 | Liquid Glass failure for tester | Duplicate borders/position modifiers removed; regression-gated | Local: Passed. Physical: Pending. | Candidate verification pending | Inspect material/control rendering at supported text sizes and Reduce Motion. |
| 37 | Use Mugsy instead of fire icon | Existing code-native Mugsy coach retained; fire remains sensory taxonomy only | Local: Passed. Physical: Pending. | Candidate verification pending | Verify approved Mugsy coaching; preserve sensory taxonomy. |
| 38 | Repair tagging and search by name | Existing display-name/account search and caller-bound tag RPC retained | Local: Passed. Physical: Pending. | Candidate verification pending | Search tags by name; verify caller-bound permission/denial. |
| 39 | Put journal below caption in detail | Existing caption-first/private-note order retained | Local: Passed. Physical: Pending. | Candidate verification pending | Verify caption/private-journal order and viewer authorization. |
| 40 | Show tagged profile picture | Existing avatar projection retained and regression-gated | Local: Passed. Physical: Pending. | Candidate verification pending | Verify authorized tagged avatars and profile routes. |
| 41 | Add photo zoom | Existing full-screen photo viewer retained and regression-gated | Local: Passed. Physical: Pending. | Candidate verification pending | Open/close full-screen photo viewer and retain carousel page. |
| 42 | Make profile identity clickable | Accepted for Feed and Journal identity | Local: Passed. Physical: Pending. | Candidate verification pending | Tap identity from Feed/Journal and preserve return state. |
| 43 | Account deletion incomplete | Existing hardened deletion worker/step-up contract retained and regression-gated | Local: Passed. Physical: Pending. | Candidate verification pending | Exercise owner-only export/delete with fresh-session, retry and acknowledgement on disposable QA. |
| 44 | Post deletion does not work | Existing caller-bound delete-owned-visit RPC retained and regression-gated | Local: Passed. Physical: Pending. | Candidate verification pending | Exercise owned post delete, cancel, denial, retry and projection removal on disposable QA. |
| 45 | Clarify published Journal entry sections and sharing meaning | Structured Sip/Cafe/Setting headings accepted while preserving audience and Private-note boundaries | Local: Focused presentation and Simulator checks passed. Physical: Pending. | Candidate verification pending | Inspect Sip/Cafe/Setting headings and private-note/share boundaries. |
| 46 | Notifications should identify actor and action | Existing deployed actor/action projection retained; historical records preserved | Local: Focused passed; current payload inspection passed. Physical: Pending receipt. | Candidate verification pending | Accept authorized actor/action copy; inspect enabled/disabled notification routing. |
| 47 | Identify who liked a post | Existing authorized reaction people, names, avatars and profile routes retained | Local: Focused passed. Physical: Pending. | Candidate verification pending | Verify authorized reaction people, type filters, paging, count and profile return. |
| 48 | Bottom navigation intermittently moves upward | Existing outer-scene keyboard inset repair retained; runtime matrix expanded | Local: Focused UI tab/keyboard and Simulator matrix passed. Physical: Physical/TestFlight pending. | Candidate verification pending | Exercise keyboard open/dismiss and repeated tabs without dock drift or hangs. |
| 49 | Simplify camera to normal photo capture | Custom controls replaced by Apple's standard still-photo camera | Local: Compile and Simulator unavailable-camera fallback passed. Physical: Camera hardware pending. | Candidate verification pending | Accept normal still-photo camera and denied/cancel paths on hardware. |
| 50 | Personal Prophet Coffee rating shows 4.2 instead of 3.7 | Personal pins average completed Mugshot scores; Cafe Pulse is excluded | Local: Focused 3.7/3.9 plus Simulator pin/detail passed. Physical: Physical/TestFlight pending. | Candidate verification pending | Verify personal completed-sip score averages; exclude Cafe Pulse. |
| 51 | Publishing remains stuck for days | Bounded exact-ID reconciliation, typed Review and truthful retry states; inaccessible originating media retained as blocker | Local: Focused queue/reconciliation and Simulator Review passed. Physical: Originating device data pending. | Historical origin evidence blocked; current recovery pending | Retain historical exact-record/media blocker; independently accept current interrupted-upload recovery. |
| 52 | Use small pins on the Profile map | Profile-only individual mint pins; clustering and regional cards disabled | Local: Simulator individual-pin/detail route passed. Physical: Physical/TestFlight pending. | Candidate verification pending | Inspect profile-only pins and detail routes without changing shared Map clustering. |
| 53 | Explain the two reflection reminder settings | Renamed and explained as On this day and Weekly reflection; real schedules implemented | Local: Focused client/SQL/worker tests and production health passed. Physical: APNs receipt pending. | Current two-switch contract retest pending | Use current Reminders/Friend activity contract; verify explicit opt-in and independent save/failure. |
| 54 | Instagram destination cannot be changed | Shared normalization, clearing and owner-projection refresh implemented | Local: Focused normalization tests passed. Physical: Cross-account runtime pending. | Candidate verification pending | Edit/clear/normalize Instagram destination and check account-isolated profile refresh. |
| 55 | Replace “Fresh public sips” | Changed to “See what everyone is sipping” | Local: Simulator presentation passed. Physical: Physical/TestFlight pending. | Candidate verification pending | Inspect current Everyone-scope copy in compact/large text. |
| 56 | Make caption text as bold as the drink name | Owner reversed the requested styling; build 8 restores regular rendering and matching regular truncation metrics in Feed and detail | Local: Generic compile plus seven focused presentation-policy tests passed; signed build-8 candidate launched on the connected iPhone. Physical: TestFlight acceptance pending. | Owner override retained; regression pending | Preserve owner-selected regular captions and matching truncation behavior. |
| 57 | Swipe the photo carousel directly in Feed | Ordered, lazy adjacent-page Feed pager with stable photo identity | Local: Focused ordering/loading plus Simulator gesture passed. Physical: Physical/TestFlight pending. | Candidate verification pending | Swipe ordered Feed photos, enter detail and return/recycle without losing page. |
| 58 | Cannot tap the coffee shop | Cafe labels route by canonical ID across Feed, detail, Journal and Profile surfaces | Local: Focused UI and Simulator canonical-route checks passed. Physical: Physical/TestFlight pending. | Candidate verification pending | Open canonical cafe from Feed/detail/Journal/Profile. |

## Live Screenshot Feedback coverage and supplemental observations

The audit coordinator reviewed **all 60 currently exposed cards** in the
authenticated, virtualized App Store Connect Screenshot Feedback view on
November 30 by scrolling through it. Xcode itself remains signed out. The
original 58-row ledger was a selective historical package inventory; those
packages and the live cards overlap. **Do not add 58 and 60, or treat this
document's row numbers as a unique report count.** This coverage statement
applies to the inspected screenshot-feedback view, not every historical
package or feedback channel.

The following 33 supplemental observations retain rows 59–91 so the first 58
never move. Related original rows are explicit cross-matches; matching symptoms
do not establish identical report identity or acceptance. Three Your Mix
friend/public proposals have distinct displayed ages and remain separate card
observations. The initial order observation may overlap one of them. Other
possible same-card observations are retained until identity/context can settle
the relationship. This is an in-progress ledger, not a finalized global count.

New feedback is paraphrased. Raw screenshots, reporter names, account IDs and
new opaque report identifiers remain outside this public artifact. One new
report ID is captured in local App Store Connect evidence; the remaining new
identities/context are incomplete. No resolution control was changed.

The reaction glyph report matched the audited baseline and has a valid native
assertion RED plus a scoped presentation fix with native regression GREEN; see
[reaction TDD evidence](REACTION_TDD.md). The keyboard complaint retains
current runtime acceptance because source dismissal controls predate the
report. Cosmetic or underspecified product requests never silently become new
features. A reproduced current composition obstruction, data loss/duplication,
consent failure or other release-critical regression blocks handoff.

| # | Paraphrased observation / captured origin | Release classification / cross-match | Current disposition | Next evidence; no report resolved |
| ---: | --- | --- | --- | --- |
| 59 | Reaction starts as a heart and becomes a thumbs-up. Submitted 2026-09-26 6:20 PM Eastern; 0.5.3 (8), iPhone 17 Pro, iOS 26.6.2. | Confirmed presentation defect repaired locally; block if actual reaction state/meaning is corrupted. New behavior report, related to #8 expressive reactions; not the same requested feature. | source confirmed glyph mismatch; native regression GREEN; UI/device pending | Accept neutral/selected glyphs on rendered Feed/detail and preserve explicit Love/Laugh/Yummy; remaining UI/device and exact TestFlight acceptance stay separate. |
| 60 | Missing Done/Return keyboard dismissal prevents composing a post. Submitted 2026-09-14; 0.5.3 (6), iPhone 17, iOS 26.6.1. | Potential release blocker if current core composition is obstructed. New composition obstruction; related to #48 keyboard/dock behavior, distinct from the tab-position symptom. | Current Elsewhere composition route PASS; physical keyboard and exact TestFlight pending | Retain the successful current composition route and conditional-keyboard boundary; complete physical keyboard/Done and exact replacement-TestFlight acceptance. |
| 61 | Mugsy artwork feels too large. Newly observed live screenshot-feedback list; report date/build/device not yet captured. | Cosmetic request; defer unless current content or controls are obscured. No exact match among the original 58. Related #37 chooses Mugsy over fire, not its size; no new sizing approval is inferred. | new unkeyed cosmetic request | Capture exact ID/screen; compare present approved artwork sizing and accessibility; retain brand/identity and defer cosmetic redesign. |
| 62 | Cafe heading typography emphasis is requested. Newly observed live screenshot-feedback list; report date/build/device not yet captured. | Typography suggestion; deferred product decision. No exact match among the original 58. Related #45 concerns section meaning and #56 concerns regular captions; neither approves this Cafe-heading style. | new unkeyed design request | Capture exact ID/screen and intended text; preserve current brand typography, owner caption override and private/shared section meaning. |
| 63 | Owner wants to edit a sip without deleting it. Newly observed live screenshot-feedback list; report date/build/device not yet captured. | Existing owner-edit regression check; fix a confirmed unavailable/broken core path. No exact match among original rows. Current main has Edit Sip controls and EditSipView; #44 covers deletion and is a related but distinct behavior. | new unkeyed existing behavior check | Capture report identity/content type; exercise authorized Edit Sip, cancel/save/failure and retained photos/audience without requiring deletion. |
| 64 | Favorite Spots editing is requested. Newly observed live screenshot-feedback list; report date/build/device not yet captured. | Existing profile-edit regression check; assess current candidate. No exact match among the original 58. Current main exposes an owner Edit action and ProfileFavoriteSpotsEditor; profile layout rows do not close this request. | new unkeyed existing behavior check | Capture exact ID and scenario; edit/remove/cancel/save Favorite Spots through current controls, handle failure and owner switch, and confirm public projection refresh. |
| 65 | Separate sip and cafe ranking is requested. Newly observed live screenshot-feedback list; report date/build/device not yet captured. | Product clarification; defer new ranking features. Related #50 distinguishes personal completed-sip averages from Cafe Pulse, but separate ranking is not the same request. No new ranking specification is inferred; popularity-pressure mechanics remain deferred. | new unkeyed product request | Capture full report and intended ranking meaning; regression-test sip score versus cafe aggregate now; defer additional ranking until explicitly scoped. |
| 66 | Your Mix ordering is questioned. Newly observed live screenshot-feedback list; report date/build/device not yet captured. | Behavior clarification/regression check; no automatic feed redesign. No exact original-row match. Current Your Mix explains a blend of friend activity, recency, taste and nearby cafes; #55 changes scope copy, not ordering. | new unkeyed feed order check | Capture exact ID/full comment; compare actual stable ranking/refresh/pagination to the existing contract; fix only a demonstrated ordering defect. |
| 67 | Urgent defect report without a specific issue in its brief text. Live App Store Connect Screenshot Feedback reviewed November 30; build 0.5.3 (6), displayed age 78 days; exact submission metadata not yet captured. | Needs screenshot/context triage; no severity inferred. No exact original-row match can be established from the brief text. | new unkeyed context required | Capture the affected screen, expected action and actual outcome; reproduce current behavior before assigning a release blocker. |
| 68 | Text alignment adjustment requested. Live App Store Connect Screenshot Feedback reviewed November 30; build 0.5.3 (6), displayed age 81 days; exact submission metadata not yet captured. | Cosmetic; defer unless readability or control use is impaired. Related layout concerns in #9/#18 are not proof this separate card was addressed. | new unkeyed cosmetic request | Capture exact screen and compare current layout, large text and accessible reading order; retain approved layout. |
| 69 | A displayed concept or label is not understood. Live App Store Connect Screenshot Feedback reviewed November 30; build 0.5.3 (6), displayed age 81 days; exact submission metadata not yet captured. | Comprehension request awaiting context. Potential relation to #45 section meaning or #53 reminder explanations is unconfirmed. | new unkeyed context required | Capture the exact concept and screen; evaluate current copy against its actual action without inventing a feature. |
| 70 | Settings controls cannot be changed. Live App Store Connect Screenshot Feedback reviewed November 30; build 0.5.3 (6), displayed age 81 days; exact submission metadata not yet captured. | Potential release blocker if current consent or essential settings cannot be changed. Related #53 notification controls and #54 profile destination editing are not interchangeable with this card. | new unkeyed settings regression | Capture affected settings; test current confirmed state, pending/failure/retry, OS permission and owner switch. Prioritize any reproduced consent failure. |
| 71 | Your Mix friend/public membership proposal, card aged 81 days. Live App Store Connect Screenshot Feedback reviewed November 30; build 0.5.3 (6), displayed age 81 days; exact submission metadata not yet captured. | Product suggestion; preserve current ranking until a scoped decision. One of three distinct live cards about combining friend and public content; current Your Mix already describes a blend. #55 is copy, not membership policy. Possible same-card observation(s): #66. | new unkeyed feed product request | Capture full proposal and report identity; compare actual membership to current contract and defer redesign. |
| 72 | Your Mix friend/public membership proposal, card aged 83 days. Live App Store Connect Screenshot Feedback reviewed November 30; build 0.5.3 (6), displayed age 83 days; exact submission metadata not yet captured. | Product suggestion; preserve current ranking until a scoped decision. Distinct live card from the 81-day and 90-day proposals; do not collapse cards without identities. Possible same-card observation(s): #66. | new unkeyed feed product request | Capture full proposal and report identity; verify existing scope membership and privacy before proposing a change. |
| 73 | Your Mix friend/public membership proposal, card aged 90 days. Live App Store Connect Screenshot Feedback reviewed November 30; build 0.5.3 (6), displayed age 90 days; exact submission metadata not yet captured. | Product suggestion; preserve current ranking until a scoped decision. Distinct live card from the 81-day and 83-day proposals; relation to initial observation #66 remains unconfirmed. Possible same-card observation(s): #66. | new unkeyed feed product request | Capture full proposal and report identity; retain existing ranked blend and explicit Friends/Everyone scopes. |
| 74 | An additional occasion text field is suggested. Live App Store Connect Screenshot Feedback reviewed November 30; build 0.5.3 (6), displayed age 90 days; exact submission metadata not yet captured. | New product input suggestion; deliberately defer feature expansion. Related #45 setting/section meaning does not authorize a new required occasion field. | new unkeyed product request | Capture intended use; inspect current setting/name/note affordances and defer added schema or composer steps. |
| 75 | Repeated photos appear in a sip. Live App Store Connect Screenshot Feedback reviewed November 30; build 0.5.3 (6), displayed age 92 days; exact submission metadata not yet captured. | Fix a reproduced media duplication; assess data impact. Related #16 photo order/cover handling and #51 recovery are possible boundaries, not an established same report. | new unkeyed media regression | Capture which surface duplicates photos; test selected media, upload acknowledgement, reload and display deduplication with safe fixtures. |
| 76 | An individual sip score differs from the map pin score. Live App Store Connect Screenshot Feedback reviewed November 30; build 0.5.3 (6), displayed age 92 days; exact submission metadata not yet captured. | Existing score-policy regression/explanation check. Related #50 distinguishes completed-sip averages from Cafe Pulse. Individual sip and cafe aggregate can intentionally differ. | new unkeyed rating policy check | Compare the exact sip, current completed-sip cafe average and pin/detail labels; fix only a violated policy or misleading label. |
| 77 | A composer or detail section is unclear. Live App Store Connect Screenshot Feedback reviewed November 30; build 0.5.3 (6), displayed age 92 days; exact submission metadata not yet captured. | Comprehension request awaiting screenshot/context. No exact match can be inferred from a generic unclear-section comment; #45 is related only. | new unkeyed context required | Identify the section and decision it asks the tester to make; evaluate current wording/layout without adding scope. |
| 78 | Editing criterion explanatory subtitles is requested. Live App Store Connect Screenshot Feedback reviewed November 30; build 0.5.3 (6), displayed age 92 days; exact submission metadata not yet captured. | Product customization suggestion; defer unsupported editing. Related #34/#35 address criterion names/relevance, not a locked requirement for subtitle customization. | new unkeyed product request | Capture intended field; verify existing custom-criterion/name controls and defer new subtitle editing unless explicitly scoped. |
| 79 | A long-press photo-reordering gesture is requested. Live App Store Connect Screenshot Feedback reviewed November 30; build 0.5.3 (6), displayed age 92 days; exact submission metadata not yet captured. | Interaction suggestion; verify existing organizer and defer new gesture. Related #16 protects cover/order/deletion. Current Publish already offers Organize photos; a specific new gesture is separate. | new unkeyed photo organizer request | Accept existing ordered-photo organizer, cover preservation and persistence; capture desired gesture before any redesign. |
| 80 | Matcha support is requested. Live App Store Connect Screenshot Feedback reviewed November 30; build 0.5.3 (6), displayed age 92 days; exact submission metadata not yet captured. | Existing breadth regression check; no assumption the feature is absent. Current Home V3 method/drink registry includes matcha; historical build6 feedback does not establish a current gap. | new unkeyed existing behavior check | Accept current matcha setup, relevant reflection criteria, private save/reopen and optional sharing boundaries. |
| 81 | Some photos fail to reload after weak connectivity. Live App Store Connect Screenshot Feedback reviewed November 30; build 0.5.3 (6), displayed age 92 days; exact submission metadata not yet captured. | Release-critical if media is lost; otherwise reproduce and fix retry failure. Related #57 carousel retention and #51 recovery cover adjacent boundaries, not an established identical failure. | new unkeyed media recovery regression | Distinguish upload/persistence from viewer image loading; test poor-service failure, retry, relaunch and authorization expiry without replacing content. |
| 82 | The app cannot advance from a screen. Live App Store Connect Screenshot Feedback reviewed November 30; build 0.5.3 (6), displayed age 93 days; exact submission metadata not yet captured. | Potential core-flow blocker; context and reproduction required. Possibly related to #51 publication recovery, but the captured screen must identify the path. | new unkeyed stuck flow regression | Capture screen/action/network state; test the current successful route and truthful failure/retry/exit without fabricating completion. |
| 83 | Numbered progress is unclear. Live App Store Connect Screenshot Feedback reviewed November 30; build 0.5.3 (6), displayed age 93 days; exact submission metadata not yet captured. | Existing progress/completion-policy regression check. Related #15/#26 require a single final completion indicator; active-step progress and final receipt are distinct. | new unkeyed progress clarity check | Identify whether the card shows active progress or confirmed completion; preserve locked single-receipt behavior and accessible progress labels. |
| 84 | A post or its photos appear duplicated. Live App Store Connect Screenshot Feedback reviewed November 30; build 0.5.3 (6), displayed age 93 days; exact submission metadata not yet captured. | Potential release blocker if current durable publication duplicates. Related #51 recovery and #16 photo handling; distinct card from the 92-day media complaint. Possible same-card observation(s): #75. | new unkeyed duplicate publication regression | Test stable operation/visit IDs, lost-response reconciliation and partial-media retries; distinguish repeated rendering from duplicate durable records. |
| 85 | Reaction totals appear incorrect. Live App Store Connect Screenshot Feedback reviewed November 30; build 0.5.3 (6), displayed age 94 days; exact submission metadata not yet captured. | Reaction data/visibility regression check. Related #8 expressive reactions and #47 authorized reaction people/counts; separate card retained. | new unkeyed reaction count regression | Verify add/change/remove/failure, viewer-authorized counts, type filters, pagination and old-client fallback with safe identities. |
| 86 | Reaction selections do not work. Live App Store Connect Screenshot Feedback reviewed November 30; build 0.5.3 (6), displayed age 95 days; exact submission metadata not yet captured. | Fix a reproduced existing social-action failure. Related #8 expressive choices; this is distinct from the neutral-glyph complaint #59. Possible same-card observation(s): #59. | new unkeyed reaction mutation regression | Check current RPC availability, kind selection, stale/account denial, retry and optimistic rollback; never misrepresent a failed mutation as saved. |
| 87 | The existing Edit Sip action fails. Live App Store Connect Screenshot Feedback reviewed November 30; build 0.5.3 (6), displayed age 95 days; exact submission metadata not yet captured. | Fix a reproduced owner-edit failure; no new edit feature presumed. Current main has Edit Sip. Relation to initial observation #63 cannot be deduplicated without exact report identity. Possible same-card observation(s): #63. | new unkeyed edit regression | Capture exact card/context; test authorized edit/cancel/save/failure and retained photos/audience, including stale/account changes. |
| 88 | Cafe selection fails. Live App Store Connect Screenshot Feedback reviewed November 30; build 0.5.3 (5), displayed age 96 days; exact submission metadata not yet captured. | Potential core-composer blocker if reproduced. Related #33 Map search and #58 cafe navigation are different entry points; retain this selection card. | new unkeyed cafe selection regression | Accept normal Add cafe selector/search/result selection, keyboard dismissal, current draft preservation and unavailable/offline paths. |
| 89 | Checkmark controls do not respond. Live App Store Connect Screenshot Feedback reviewed November 30; build 0.5.3 (5), displayed age 96 days; exact submission metadata not yet captured. | Context-dependent interaction regression; reproduce before classification. Possible relation to #15/#26 completion is unconfirmed; a selection checkbox is not a completion receipt. | new unkeyed context required | Capture the exact control and promised state transition; test current hit target, selection persistence and accessible state. |
| 90 | Deleting a post is requested or unavailable. Live App Store Connect Screenshot Feedback reviewed November 30; build 0.5.3 (5), displayed age 96 days; exact submission metadata not yet captured. | Existing destructive-flow regression gate. Related original #44 covers post deletion; this later live card remains a distinct observation until identity is captured. | new unkeyed delete regression | Verify owned delete/cancel, denial, failure/retry and downstream removal with disposable posts; never delete real tester content for QA. |
| 91 | Removing a selected photo is requested or unavailable. Live App Store Connect Screenshot Feedback reviewed November 30; build 0.5.3 (5), displayed age 96 days; exact submission metadata not yet captured. | Existing photo-edit regression gate. Related original #16 covers photo removal/cover repair; preserve this distinct card observation until identified. | new unkeyed photo delete regression | Verify current add/remove affordances, cover index and ordering, cancel/relaunch and protected pending media. |

Report 51 is an exact-record preservation issue: the historical frozen
submission/media was unavailable in accessible containers. Preserve that row,
its audience and uncertainty. Do not recreate it, merge it into a later visit
at the same cafe, or claim success from an unrelated completed post. Current
publication retry can be verified independently with safe deterministic
fixtures. Access to the original installation or original media is the precise
missing evidence for that historical incident.

The 58-row source remains a preserved September 16 snapshot. Fresh
App Store Connect observations are cross-matched above without changing source
report order or any live resolution control. Complete missing identities and
context before claiming a deduplicated live report count. Further observations
are appended rather than replacing historical evidence.

## Release and rollout decision boundaries

- **Pre-handoff blockers:** a confirmed core crash/hang, data loss or duplicate
  durable write, account/privacy leak, broken auth/publication/recovery/deletion,
  consent escalation, incompatible live contract or unsafe package/signing.
  Missing required final-candidate Simulator or connected-iPhone evidence also
  blocks a ready-to-upload claim. Keep failed, unexecuted and blocked checks
  distinct.
- **Post-upload acceptance:** the exact processed TestFlight build, production
  APNs receipt/tap, and report-level tester acceptance occur after separately
  authorized distribution. They cannot be demanded before the first replacement
  upload or silently marked complete beforehand.
- **Independent Mugsy hold:** keep SHADOW, its original start and the empty pilot.
  The original policy's earliest seven-day review is **December 2, 2:38 PM
  Eastern**. Smart-copy v2 has its own observation window beginning November 30,
  with the earliest seven-day review **December 7, 2:53 PM Eastern**. Time alone
  does not authorize a pilot, ongoing sends or live promotion. Compatible client
  distribution can proceed with SHADOW retained after its own release gates pass.
- **Completion standard:** no untriaged candidate item and no unresolved
  release blocker, with every remaining commitment assigned a clear deferred,
  operational or exact-build acceptance gate. This is not a claim that the
  product roadmap is empty or that any recorded or newly inventoried feedback
  has been resolved.
