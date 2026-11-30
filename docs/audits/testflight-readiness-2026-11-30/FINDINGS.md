---
document_type: historical
status: acceptance-blocked
date: 2026-11-30
---

# Candidate findings and acceptance ledger

This table gives each audit finding a severity, affected journey, source,
evidence, owner and next action. Severity describes its established impact;
the disposition describes current proof. A locally fixed P1 is not an unresolved
P1 product finding, but local proof does not establish physical or TestFlight
acceptance. P2 Journal is an unattributed diagnostic, not a confirmed second
clipping defect. **HOLD** follows from missing essential acceptance.

All entries are owned by **Codex** for implementation/evidence. The owner only
needs to unlock the Mac for blocked automation and later authorize the manual
release. Exact-build tester feedback acceptance belongs to the owner/testers
after distribution. Baseline feedback and roadmap decisions remain separately
preserved in the [disposition ledger](ROADMAP_AND_FEEDBACK.md).

| ID | Severity / journey | Source or build | Evidence / disposition | Next action |
| --- | --- | --- | --- | --- |
| OWN-01 | P1 account isolation — place-share import | Baseline `ad321bb`; fix `c2e1f22` | Suspended A response populated B locally; actual-source RED, owner-activation/frozen-transport/durable-owner fix and 13 native cases GREEN. [Record](PLACE_IMPORT_TDD.md) | Accept real extension/account-switch behavior on the signed candidate; live adapter is outside the injected suite |
| PRIV-01 | P1 privacy — discovery analytics | RED `779aa5e`; fix `eed17ba` | Cafe UUID serialized contrary to analytics contract; 12 native cases GREEN with typed exclusion. No historical production transmission claim. [Record](SECURITY_AND_RELEASE.md) | Preserve serializer contract; verify normal candidate identity/sign-out behavior |
| REC-01 | P2 core logging — Home Log a make | Fix `0709934`; GREEN `e2414bc` | Frozen owner-bound transient route repairs Draft unavailable; six native methods and six-template UI pass. [Record](UI_RECOVERY_TDD.md) | Hardware logging/relaunch and later actual build-8 upgrade |
| REC-02 | P2 recovery — explicit Cafe Session Resume | Fix `0709934`; GREEN `e2414bc` | Exact owner/draft/reference/session/cafe/membership restoration; five methods/17 examples and 255.628-second UI continuation pass. Fresh Add remains fresh. [Record](UI_RECOVERY_TDD.md) | Hardware interruption/relaunch; retain fresh-start versus explicit Resume contract |
| UI-01 | P2 interaction semantics — neutral Like | RED `8e542e1`; fix `4d263d5` | Native regression GREEN; neutral thumb across Feed/detail, explicit reactions preserved. [Record](REACTION_TDD.md) | Rendered hardware and exact feedback acceptance |
| UI-02 | P2 DEBUG preview — onboarding handoff | Fix `ff5fad9`; GREEN `e2414bc` | Preview dismisses correctly; 27.259-second tour passes. DEBUG preview is not real provider onboarding. [Record](UI_MAINTENANCE.md) | Normal signed launch/auth acceptance remains separate |
| AX-01 | P2 accessibility — tour labels | Fix `0709934`; GREEN `e2414bc` | Remove overriding parent label; child headings/actions are accessible in the tour UI pass. [Record](UI_RECOVERY_TDD.md) | Spoken focus/labels on hardware |
| AX-02 | P2 accessibility — Map legend | Fix `727a3ec`; consumer `68a81eb` | Static semantic grouping removes tiny unlabeled decoration from the audited path; latest compact Map stage passes. [Record](ACCESSIBILITY_TDD.md) | Spoken legend representation on hardware |
| AX-03 | P2 accessibility — Home completion controls | Fix `727a3ec`; GREEN `ff2efaa` | Hit bounds moved inside Save as recipe/setup-update/History labels; affected framework journey passes. [Record](ACCESSIBILITY_TDD.md) | Hardware target/focus acceptance |
| AX-04 | P2 accessibility — Home saved progress | Fix `4b30b64`; GREEN `ff2efaa` | Saved toolbar receives intrinsic size/padding; all three Home audit stages pass. [Record](ACCESSIBILITY_TDD.md) | Hardware largest-text acceptance |
| AX-05 | P2 accessibility — Feed/icon controls | Fix `4b30b64`; consumer `68a81eb` | Decorative sparkles hidden; dismiss/shared icon labels at least 44 points while visuals retained; compact Feed audit passes. [Record](ACCESSIBILITY_TDD.md) | Hardware reachability/focus acceptance |
| AX-06 | P2 accessibility — Journal summary | Fix `0c1c71`; consumer `68a81eb` | Confirmed single-line truncation removed; retained current screenshot shows complete summary in two lines. Whole Journal audit still has one separate anonymous issue. [Record](ACCESSIBILITY_TDD.md) | Do not close whole Journal audit from the repaired summary screenshot |
| AX-07 | P2 accessibility — compact Feed explanation | Fix/consumer `68a81eb` | Full-width unchanged explanation replaces the clipped narrow subtitle; compact Feed audit passes. [Record](ACCESSIBILITY_TDD.md) | Hardware largest-text consumer acceptance |
| AX-08 | P2 diagnostic / acceptance uncertainty — Journal | `68a81eb`, `compact-two.xcresult` | One TextClipped report has no associated element; bundle 1 PASS/1 FAIL. Remote accessibility session creation also failed. No further source defect established. [Record](ACCESSIBILITY_TDD.md) | After unlock, identify the element with largest-text and spoken accessibility evidence; retain failure without suppressing the category |
| BE-01 | P2 backend compatibility — cafe enrichment | PR #125, production migration `20261130220038` | Read-only authenticated 42501 reproduced; 37 focused checks and separately authorized production repair verified; 26 protected fingerprints and grants/visibility preserved. [Receipt](RESOLVER_DEPLOYMENT_RECEIPT.json) | Preserve old-client contract and sealed helpers; no further production change authorized |
| REL-01 | Release gate — version/provisioning/resources | 0.5.3 (28), Release `68a81eb` | All four App Store signatures/profiles, bundle versions, expected entitlements/privacy/catalog/18 artwork pass. [Receipt](RELEASE_PACKAGE.json) | Recheck unused build number and current-base repository gates before later manual upload |
| REL-02 | P2 packaging — required API reasons | Release `68a81eb` | C617.1 and 35F9.1 declared; signed manifest equals source, tracking/collection unchanged. [Record](SECURITY_AND_RELEASE.md) | Preserve source/package agreement; later archive/upload checks remain separate |
| REL-03 | Essential acceptance — physical candidate | Installed `727a3ec`; latest Debug `a43efc5` not installed | 54-file pre-install backup and in-place install succeed; no post-install comparison, normal launch or walkthrough credited. Mac locked/CoreDevice unavailable. [Record](PERFORMANCE_ACCESSIBILITY.md) | Pending Mac unlock; automate latest install, preservation comparison, H01–H08 journeys and bounded hardware checks |
| REL-04 | P3 repository bookkeeping — deployed migration record | Merged PR #127, `f003579` | Main now names actual migration 20261130220038 and records the separately approved deployment; reviewed SQL bytes unchanged, 37 focused checks and Static checks PASS. [Receipt](../cafe-summary-authority-2026-11-30/DEPLOYMENT_RECEIPT.json) | Closed bookkeeping item; no new production action or client acceptance inferred |
| DEP-01 | P2 maintenance — dependency advisories | Committed swift-crypto 4.5.0 | Version matches tracked; no selected CryptoExtras source product/affected call or dynamic link identified. Bounded reachability review, not a clean scan. [Record](SECURITY_AND_RELEASE.md) | Review a compatible dependency maintenance change separately |
| TOOL-01 | Test infrastructure — isolated SQL eras | `a43efc5` | Legacy/current lifecycle fixture split retains 36 original exception assertions plus current auth guard; both runners and final full-static GREEN. No product/migration changes. [Record](BACKEND_QA.md) | Keep current consent contract mandatory in its current-history runner |
| TOOL-02 | Test infrastructure — stale expectations and taps | Named checkpoints in runtime manifest | Five native maintenance failures and seven initial UI failures have named passes; compact Saved interior tap avoids floating Add. Failed bundles retained. [Record](RUNTIME_MATRIX.md) | Preserve fixture boundaries and seven skipped legacy UI journeys; do not count them as accepted |
| MAINT-01 | P3 maintenance — compiler warnings | Current Swift 5.0 build | Deprecated Postgrest initializer/future Swift 6 actor-default warning; Debug and Release compile. [Record](SECURITY_AND_RELEASE.md) | Separate compatible cleanup; no broad actor refactor in this release |

Distribution, actual production APNs, build-8 upgrade and exact feedback closure
are explicitly **awaiting processed-build TestFlight acceptance**. Held feature
PRs are **deferred**. Source-fixed findings above are **locally verified before
upload** within their named boundaries; REL-03 and AX-08 remain required
acceptance work. No critical/high defect is being waived by the HOLD verdict.
