---
document_type: historical
status: in-progress
---

# Runtime acceptance matrix — candidate 0.5.3 (28)

**Release state: HOLD.** All 35 distinct primary selectors have cumulative
passing evidence: 28 retained baseline passes plus seven named reruns. This is
not a fresh 35-case GREEN batch. The final signed Release package now passes at
`68a81eb`; [the candidate manifest](CANDIDATE_MANIFEST.json) and
[package receipt](RELEASE_PACKAGE.json) record its source and hashes.

The compact run at `0c1c71` remains six PASS / two FAIL / eight, zero skips.
The follow-up at `68a81eb` passes Saved XXXL in 23.260 seconds and Map, Feed and
Saved framework stages. Journal still reports one anonymous `.textClipped` issue
with no associated element. That two-method bundle is one PASS / one FAIL, zero
skips; current-source overall compact GREEN is not established. The device
Debug package at `a43efc5` builds and verifies but is not installed. Earlier
phone source `727a3ec` is installed; post-install comparison, normal launch and
walkthrough remain blocked by Mac lock/CoreDevice loss. No physical or
TestFlight acceptance is claimed.

This map covers current main plus readiness hardening and excludes the held draft
stack. The parent owns runtime, hosted probes and hardware work. Each result
belongs to its recorded source/configuration, not automatically to later builds.

The [selector manifest](RUNTIME_SELECTORS.json) supplies 35 unique primary iOS 27
XCTest selectors in `primary.selectors`, their fixture boundaries in
`primary.cases`, exact native case references with whole-suite execution selectors
in `unit_coverage`, and separate compact, iPad and minimum-OS sets. Every listed
identifier was matched to current test source. Selector existence is not proof of
test success. Swift Testing method filters have previously executed zero cases;
prefer the manifest's `run_suite` selectors and verify nonzero execution counts.

## Configuration and evidence boundary

- Use one normally signed Debug Simulator candidate with a separately verified
  inert backend and an **empty `MUGSHOT_POSTHOG_PROJECT_TOKEN` in its generated
  Info.plist**. Leave production source configuration and signing intact. Every
  primary UI case passes `--ui-testing`, but that does not automatically configure
  the ordinary test host or an unparameterized launch.
- `SupabaseConfiguration.load` reads environment values before Info.plist values;
  confirm both. Analytics configuration reads Info.plist, so a launch-environment
  token override alone does not establish analytics isolation. Never print
  credentials while verifying the installed configuration.
- `--ui-testing` seeds local data, bypasses ordinary auth restoration and prevents
  root analytics initialization. Shell cases exercise production navigation with
  synthetic account data. Activity, preferences, Weekly Pour and refresh previews
  inject fictional services: they do not establish real Auth, API, APNs or worker
  behavior. Home synchronization explicitly refuses its live transport under
  this fixture flag.
- Keep actual Auth/API/Storage probes on the identified disposable QA branch with
  inactive schedules. SQL contracts seed and mutate fixtures; they are never
  production read checks. Preserve SHADOW and its independent observation gates.
- For each executed case retain selector, source commit/configuration, device/OS,
  result bundle, actual outcome and failure detail. Attach only screenshots that
  were actually captured. Skips, zero executions, environment failures and tests
  that cover only previews remain separately labeled.

## Primary execution recorded after the initial plan

The parent completed the 35-case batch on iPhone 17 Pro Simulator / iOS 27.0.
The actual failed bundle is
`.codex/testflight-readiness-2026-11-30/primary-ui.xcresult`; its summary records
28 passes, seven failures and zero skips. The selector manifest preserves every
case's `baseline_result` and the attachment-manifest path. Source inspection,
failure logs, hierarchies and actual video frames informed the classifications
in [UI_MAINTENANCE.md](UI_MAINTENANCE.md). The original failures and
their later passes are retained separately in the manifest. The seven original
failed selectors have these completed reruns:

| ID | Passing checkpoint / result bundle | Duration | Boundary |
| --- | --- | --- | --- |
| UI03 | `e2414bc` / `deterministic-acceptance.xcresult` | 27.259 s | DEBUG design tour, all stops and first-sip guide |
| UI11 | `64c1558` / `focused-recovery-green.xcresult` | 55.778 s | Footer-aware criteria actions and Cafe handoff |
| UI13 | `e2414bc` / `deterministic-acceptance.xcresult` | 255.628 s | Explicit Resume, second sip and continued session; Reduce Motion state proof |
| UI16 | `64c1558` / `focused-recovery-green.xcresult` | 168.901 s | Direct recipe Log a make and private save |
| UI17 | `ff5fad9` / `native-ui-maintenance.xcresult` | 83.947 s | Guided pour-over and cold-brew batch resume |
| UI24 | `ff5fad9` / `native-ui-maintenance.xcresult` | 35.828 s | Exact Harborlight category/Undo and relaunch state |
| UI33 | `64c1558` / `focused-recovery-green.xcresult` | 20.760 s | Populated Journal reminder scrolls with content |

All bundles in this table are under
`.codex/testflight-readiness-2026-11-30/`. Their containing batches retain their
own failures; a passing row does not recolor the whole bundle.

UI01–UI03 enter through explicit **DEBUG design-QA flags**. They establish
component or preview-to-shell behavior only. `requiresSignedInOnboarding` remains
false in Release, and these tests do not establish a real authenticated-session
or normal Release onboarding journey.

The follow-up maintenance bundle executed 631 cases: **623 native passes, one
opt-in hosted skip, two UI passes and five UI failures**. The five old native
fixture/expectation failures are GREEN. Guided Home/batch resume and exact
Harborlight Undo passed. The remaining UI failures led to the focused recovery
work in [UI_RECOVERY_TDD.md](UI_RECOVERY_TDD.md), whose source fixes are now GREEN
for the relevant boundaries: **11 native methods / 23 parameterized examples**
passed at `e2414bc` in the deterministic run. The mixed focused run's ISO8601 fixture failure and interrupted Cafe Session
remain historical failures; see that report for the successful reruns. The
original maintenance failure remains retained as
`.codex/testflight-readiness-2026-11-30/native-ui-maintenance.xcresult`.

## Eight audit areas

The mapped native cases passed in the retained full-native maintenance run;
the primary UI selectors have cumulative checkpoint passes. Hosted evidence is
listed separately below. The last column records remaining acceptance boundaries,
not missing product implementation. None of these local results establishes
candidate-wide physical or TestFlight acceptance.

| Area | Primary UI coverage | Retained native evidence | Hosted / hermetic coverage | Remaining runtime boundary |
| --- | --- | --- | --- | --- |
| A1 — Launch, identity and onboarding | UI01–UI03, UI06 | `MugshotOnboardingTests`; `AuthSessionIdentityTests`; `AccountScopedLocalStateTests` | `check-backend-trust-remote.mjs`; account lifecycle/security SQL | Normal launch; actual sign-in/callback, session restore, profile setup, sign-out and account switch remain outside synthetic onboarding. H01–H02. |
| A2 — Cafe/Home/Elsewhere composer, media, publication and recovery | UI07–UI15 | `LogASipV3DomainTests/elsewhereRoundTripsThroughTheBackendContextValue()`; `PendingVisitRecoveryTests/interruptedPhotoBatchResumesOnlyUnfinishedObjectsAfterReload()`; `PendingVisitOutboxTests`; `AutomaticSipRecoveryCoordinatorTests` | `check-backend-trust-remote.mjs`; `visit_insert_contract.sql`; private-photo Storage contracts | Elsewhere exact Private save/relaunch passed separately. Real Photos/camera permissions and interrupted publication still need their dedicated walkthroughs; banner preview is presentation evidence. H03. |
| A3 — Home recipes, Journal and Weekly Pour | UI08, UI16–UI22 | `HomeRecipeWorkspaceTests`; `WeeklyPourDataSourceTests`; optional hosted native Home test | `check-home-remote.mjs`; Home, recipe confidentiality/versioning and canonical Journal SQL | Explicit QA native Home transport passed separately; owner-client repeated reuse and native share export remain distinct from local/preview journeys. H03, H07. |
| A4 — Feed, People, collaboration and safety | UI04, UI12, UI15, UI33–UI35 | `PeopleDiscoveryTests`; `CollaborativeCafeListTests`; `SocialSafetyStoreTests`; `SipDetailPresentationTests/neutralLikeControlUsesThumbAndPreservesExplicitReactionGlyphs()` | `check-people-discovery-remote.mjs`; `check-backend-trust-remote.mjs`; social/list/block/report contracts | No current automated UI path accepts invitations, manages collaboration or completes report/block flows. Use disposable identities and record those manual/automated walkthroughs. H02. |
| A5 — Map, Saved and cafe identity | UI10–UI13, UI23–UI27 | `CafeExperienceDomainTests`; `SavedCafeLibraryTests`; `AdaptiveMapClusteringTests`; account-scoped Map snapshot test | Backend-trust cafe admission; discovery, cafe-session and Saved-access SQL | Real location authorization/denial, accuracy and Map-to-lock ownership remain hardware checks. UI fixtures do not prove live cafe providers. H04. |
| A6 — Activity, reminders, preferences and notification lifecycle | UI28–UI33 | `ActivityInboxStoreTests`; `NotificationGroupsCoordinatorTests`; `NotificationForegroundInboxTests`; `NotificationDeviceCoordinatorTests`; `MugsySmartReminderTests` | Activity/group/Mugsy hermetic contracts and real PostgreSQL concurrency checks; Activity delivery SQL | Real registered-device ownership, APNs environments, extension artwork, cold taps, badges, revoked permission and global SHADOW remain separate. H05. |
| A7 — Privacy, ownership, account lifecycle and system entry points | UI15, UI22, UI28–UI32 | `PendingPlaceImportCoordinatorTests`; `MugshotShareTests`; `AccountDataLifecycleTests`; `MugshotAnalyticsTests`; `testMugshotTests/widgetAndShortcutDeepLinksUseOneKnownRouteContract()` | `check-account-deletion-remote.mjs`; `check-home-remote.mjs`; export/deletion/public-link/RLS SQL | Native share extension, widgets, universal-link OS handoff, account deletion/export UI and protected upgrade preservation require explicit runtime evidence. H01, H06–H07. |
| A8 — Accessibility, keyboard, navigation, performance and compatibility | UI04–UI05, UI34–UI35 plus supplemental sets | `BatteryLifecycleTests`; `AutomaticSipRecoveryCoordinatorTests/homeWorkspaceRecoveryRunsOncePerTrigger()`; `ProtectedImageStoreTests`; `MugshotPullRefreshTests` | Static asset/brand checks and bounded lifecycle contracts; no SQL substitute for hardware | Done-keyboard usability, spoken VoiceOver, final compact failures and idle/Map-to-lock performance remain distinct gates; earlier iPad/layout passes stay scoped. H04, H08. |

The manifest contains concrete native case identifiers for these mappings. Full
suite selectors are execution recommendations, not a requirement to rerun already
passing equivalent evidence without a relevant change or unresolved uncertainty.

## Consolidated iOS 27 batch

The following 35 distinct cases were planned as one prepared session. The
original batch failed seven; the final column records cumulative passing evidence
without claiming a single new all-35 run. `production_shell_fixture` means real
shell/navigation with fictional local data; `production_component_fixture` means
production onboarding without actual authentication; `isolated_preview_fixture`
means a production component with injected preview services.

| ID | Exact XCTest selector | Boundary | Cumulative checkpoint state |
| --- | --- | --- | --- |
| UI01 | `testMugshotUITests/MugshotOnboardingUITests/testFirstLaunchMarketingOnboardingShowsAllEightApprovedScreens` | `production_component_fixture` | PASS — retained baseline |
| UI02 | `testMugshotUITests/MugshotOnboardingUITests/testFirstLaunchSkipJumpsToAccountChoice` | `production_component_fixture` | PASS — retained baseline |
| UI03 | `testMugshotUITests/MugshotOnboardingUITests/testCaptureEverySipOnboardingToursTheRealAppAndStartsGuidedSip` | `production_shell_fixture` | PASS — rerun e2414bc |
| UI04 | `testMugshotUITests/testMugshotUITests/testRepeatedTabSwitchingKeepsJournalInteractive` | `production_shell_fixture` | PASS — retained baseline |
| UI05 | `testMugshotUITests/testMugshotUITests/testPlainTextSearchAndDrinkNameRemainResponsive` | `production_shell_fixture` | PASS — retained baseline |
| UI06 | `testMugshotUITests/testMugshotUITests/testJournalAccountMenuOpensSettings` | `production_shell_fixture` | PASS — retained baseline |
| UI07 | `testMugshotUITests/LogASipV3CentralHomeUITests/testCentralAddHomeOpensSetupFirstInsideComposer` | `production_shell_fixture` | PASS — retained baseline |
| UI08 | `testMugshotUITests/LogASipV3CentralHomeUITests/testHomeQuickLogSavesAnUnratedPrivateSipInTwoInputSurfaces` | `production_shell_fixture` | PASS — retained baseline |
| UI09 | `testMugshotUITests/LogASipV3CentralHomeUITests/testPopulatedSetupKeepsOneWideAddPhotosControlAndAccessibleRemoval` | `production_shell_fixture` | PASS — retained baseline |
| UI10 | `testMugshotUITests/LogASipV3CentralHomeUITests/testNormalAddSelectsSavedCafeWithoutLosingSetup` | `production_shell_fixture` | PASS — retained baseline |
| UI11 | `testMugshotUITests/LogASipV3CentralHomeUITests/testCompactCriteriaInteractionsAndSipToCafeHandoff` | `production_shell_fixture` | PASS — rerun 64c1558 |
| UI12 | `testMugshotUITests/testMugshotUITests/testSavedCafeEntryPointPreselectsCafeAndReopensSip` | `production_shell_fixture` | PASS — retained baseline |
| UI13 | `testMugshotUITests/testMugshotUITests/testCafePulseKeepsTwoTruthsAndRestoresAddAnotherAfterRelaunch` | `production_shell_fixture` | PASS — rerun e2414bc |
| UI14 | `testMugshotUITests/testMugshotUITests/testPublishedRecoveryBannerIsTruthfulAndDismissible` | `isolated_preview_fixture` | PASS — retained baseline |
| UI15 | `testMugshotUITests/testMugshotUITests/testEditorialPourDisclosuresAndSafeVisitContext` | `isolated_preview_fixture` | PASS — retained baseline |
| UI16 | `testMugshotUITests/HomeRecipesJourneyUITests/testEveryTemplateSavesIndependentlyAndLogsWithoutRequiredFeedback` | `production_shell_fixture` | PASS — rerun 64c1558 |
| UI17 | `testMugshotUITests/HomeRecipesJourneyUITests/testGuidedPourOverAndColdBrewBatchResume` | `production_shell_fixture` | PASS — rerun ff5fad9 |
| UI18 | `testMugshotUITests/HomeRecipesJourneyUITests/testCompleteDrinkLinksAndPreparesAReusableComponent` | `production_shell_fixture` | PASS — retained baseline |
| UI19 | `testMugshotUITests/WeeklyPourUITests/testCompleteStoryCaptionArchiveAndPrivateSharePreview` | `isolated_preview_fixture` | PASS — retained baseline |
| UI20 | `testMugshotUITests/WeeklyPourUITests/testQuietWeekHasImmediateExitAndJournalInvitation` | `isolated_preview_fixture` | PASS — retained baseline |
| UI21 | `testMugshotUITests/WeeklyPourUITests/testPhotoFreeAndUnratedWeeksRemainHonest` | `isolated_preview_fixture` | PASS — retained baseline |
| UI22 | `testMugshotUITests/WeeklyPourUITests/testAllPrivateShareStartsEmptyUntilExplicitInclusion` | `isolated_preview_fixture` | PASS — retained baseline |
| UI23 | `testMugshotUITests/SavedCafeRedesignUITests/testSavedDetailAndMapHandoff` | `production_shell_fixture` | PASS — retained baseline |
| UI24 | `testMugshotUITests/SavedCafeRedesignUITests/testSavedSearchCategoriesAndUndo` | `production_shell_fixture` | PASS — rerun ff5fad9 |
| UI25 | `testMugshotUITests/MapSearchRecentUITests/testLogASipRecentSelectsCafeInOneTapWithoutLosingSetup` | `production_shell_fixture` | PASS — retained baseline |
| UI26 | `testMugshotUITests/DiscoveryMapUITests/testForYouCardListAndScopeSelectorKeepMapAsTheDiscoveryHome` | `production_shell_fixture` | PASS — retained baseline |
| UI27 | `testMugshotUITests/AdaptiveMapClusteringUITests/testAdaptiveMapKeepsPinsVisibleAndRevealsRatingsWhenClose` | `production_shell_fixture` | PASS — retained baseline |
| UI28 | `testMugshotUITests/ActivityInboxUITests/testBellOpensMixedActivityAndReadAllNeverOpensAReminder` | `isolated_preview_fixture` | PASS — retained baseline |
| UI29 | `testMugshotUITests/ActivityInboxUITests/testWeeklyReminderOpensItsOriginalWeek` | `isolated_preview_fixture` | PASS — retained baseline |
| UI30 | `testMugshotUITests/ActivityInboxUITests/testUnavailableReminderExplainsAndOffersJournal` | `isolated_preview_fixture` | PASS — retained baseline |
| UI31 | `testMugshotUITests/MugsyReminderUITests/testTwoInlineTogglesSaveIndependentlyWithoutAdvancedControls` | `isolated_preview_fixture` | PASS — retained baseline |
| UI32 | `testMugshotUITests/MugsyReminderUITests/testFailedToggleShowsConfirmedChoiceAndRetries` | `isolated_preview_fixture` | PASS — retained baseline |
| UI33 | `testMugshotUITests/MugsyReminderUITests/testJournalReminderFlowsWithContentAndLeavesHeadersClear` | `production_shell_fixture` | PASS — rerun 64c1558 |
| UI34 | `testMugshotUITests/MugshotPullRefreshUITests/testPullShowsOneMugsyLoadingRegionThenFinishes` | `isolated_preview_fixture` | PASS — retained baseline |
| UI35 | `testMugshotUITests/MugshotPullRefreshUITests/testFailedRefreshPreservesFeedAndDoesNotCelebrate` | `isolated_preview_fixture` | PASS — retained baseline |

## Separate compact, tablet and older-OS checks

- **Compact iPhone / iOS 27:** the original five cases passed on iPhone SE 3
  from preserved source `ff5fad9` (`layout-compact_large_text.xcresult`). The
  `layout-products-receipt.json` retains its executable hash and inert/analytics
  checks. This is earlier-source layout evidence. The final compact run at `0c1c71`
  completed six PASS / two FAIL / eight, zero skips: Saved XXXL failed at line 137
  and the polished audit reported text clipping at Map line 618, Feed line 637
  and Journal line 649 (twice). These issues belong to two failed methods.
  Current-source compact acceptance is not GREEN.
- **iPad mini (A17 Pro) / iPadOS 27:** the initial five-case bundle was four PASS,
  one FAIL, zero skips (`layout-ipad.xcresult`, `ff5fad9`). The toggle action landed
  left of the native switch. Its corrected action delivery passed **24.615 s**
  at `a3f3f24` in `build8-ipad.xcresult`. All five distinct iPad selectors therefore
  have cumulative passes; that latter bundle still failed the separate initial
  Build 8 workspace fixture. Orientation and native export/popover remain separate.
- **Older OS:** four cases passed on **iOS 18.6**, using preserved source
  `ff5fad9` (`layout-minimum_os.xcresult`). The deployment floor is **18.5** and
  that runtime is not installed. These are older-OS smoke passes, not literal
  minimum-floor acceptance.
- **Additional edges:** unavailable preferences (11.103 s), Saved sip-to-cafe
  return (22.877 s) and single-sip Weekly Pour (9.054 s) passed at `727a3ec` in
  `accessibility-edges.xcresult`. Map Recent (30.480 s), the exact Private Elsewhere
  save/relaunch (110.962 s) and all three Home framework audit surfaces (58.339 s)
  passed at `ff2efaa` in `focused-final.xcresult`.
- **Framework accessibility:** the polished audit passed Map, Feed and Saved at
  `ff2efaa`, then failed Journal with two text-clipped issues. One exact node is
  the profile summary, visibly truncated by its single-line limit; the other
  issue is anonymous and cannot be independently assigned. The subsequent compact
  run at `0c1c71` still failed its polished audit on Map, Feed and Journal; the
  exact current element causes await attachment triage. Spoken VoiceOver remains
  separate.
- **Build 8 format compatibility:** all six methods / twelve examples passed at
  `ff2efaa` on iOS 27. See [BUILD8_COMPATIBILITY.md](BUILD8_COMPATIBILITY.md) for
  old-source schema provenance and the retained invalid-filename fixture failure.
  Source-derived fixtures do not establish an actual TestFlight upgrade.

The completed `focused-final` bundle is **nine method passes / one method fail**,
zero skips. Its device array includes parameterized examples and reports **15
passes / one fail**. These are two views of the same execution, not 24 distinct
passes; its two Journal issues belong to one failed test method.

## Hosted probes and safety prerequisites

| Probe | Actual entry point / interface | What it establishes | Completed checkpoint state |
| --- | --- | --- | --- |
| Full hosted contracts | `qa/pglite/run-remote-contracts.mjs`, normally through `scripts/verify-supabase-qa.sh <QA branch ID>` | Identified non-production branch, inactive cron and deterministic SQL/RLS contracts | PASS — isolated QA, see BACKEND_QA.md |
| Backend trust | `node qa/pglite/check-backend-trust-remote.mjs <QA branch ID> <expected QA ref>` | Real Auth, explicit profile identity, People/block filtering, cafe admission, publication, visibility and owner export | PASS — isolated QA, see BACKEND_QA.md |
| Native Home backend | `node qa/pglite/check-home-remote.mjs <QA branch ID> <expected QA ref>` | Real Auth/API/Storage, six templates, owner isolation, CAS/idempotency, private media and explicit recipe publication | PASS — isolated QA, see BACKEND_QA.md |
| People backend | `node qa/pglite/check-people-discovery-remote.mjs <QA branch ID> <expected QA ref>` | Selected-contact and invitation service contracts under explicit QA preferences and disposable identities | PASS — isolated QA, see BACKEND_QA.md |
| Deletion backend | `node qa/pglite/check-account-deletion-remote.mjs <QA branch ID> <expected QA ref>` | Disposable account deletion worker/session/recovery paths with QA-only secret and analytics erasure disabled | PASS — isolated QA, see BACKEND_QA.md |
| Native hosted Home | `testMugshotTests/HomeRecipeHostedIntegrationTests/testNativeWorkspaceMediaAndConflictRecoveryAgainstIsolatedBackend` | Actual iOS SDK workspace/media/conflict integration, only with explicit QA environment credentials | PASS — native-home-info-runtime, 2.909 s; default unconfigured skip retained |

The branch fixture refuses the production project, validates API/SQL target
identity and requires disabled schedules. The deletion harness changes QA-only
secrets; its execution belongs to the parent's already authorized disposable
backend lane. Never run these commands against production or place credentials
in this report/manifest. The final hosted SQL bundle passed 66 contracts, and the real-service probes
passed after their separately recorded repairs. The explicitly configured native
Home SDK test passed in `native-home-info-runtime.xcresult`; its earlier host
bootstrap failure and the normal opt-in skip are not erased. The disposable QA
branch was removed after verification. See [BACKEND_QA.md](BACKEND_QA.md) for the
preserved chronology and cleanup receipt. Mugsy/group/Activity concurrency
harnesses are separate local PostgreSQL evidence and must not be mislabeled as
APNs or production proof.

## Explicit gaps and hardware acceptance

| ID | Required observation | Environment / boundary | Initial state |
| --- | --- | --- | --- |
| H01 | Back up app/shared data, install build 28 in place, verify launch/version and preserved owner content; retain exact source/signing receipt | Earlier `727a3ec` build 28 installed after a 54-file durable backup; no post-install preservation comparison or normal launch credited. Latest verified Debug package is not installed. Mac lock/CoreDevice loss blocks the remaining steps; unlock request pending | HOLD |
| H02 | Normal launch and real sign-in/restore/profile setup/sign-out; switch two disposable QA identities; verify no content, cached images, draft or notification-owner bleed; exercise People/list/report/block UI | Isolated QA backend and signed client; use disposable records for mutations | PENDING |
| H03 | Complete Cafe, setup-first Home and Elsewhere; photo-free/unrated private Home; real picker/camera denial, limited/revoked access; interrupt a multi-photo save, relaunch, retry once and verify audience/media/draft preservation | Simulator where authoritative, then connected hardware for camera/permission/signing behavior | PENDING |
| H04 | Map location allowed/denied, leave Map, background/lock, then reopen; observe balanced location ownership, recovery traffic, CPU/thermal state and absence of crashes or repeated empty sync | Signed hardware; Simulator is not battery/thermal acceptance | PENDING |
| H05 | Independently verify both choices and OS permission; foreground/background/terminated routing, badge/read convergence, sign-out/account reassignment, malformed/expired fallback and rich artwork | Signed hardware; sandbox and production/TestFlight evidence remain separate. Do not promote SHADOW or create a fresh owner-preview send from earlier authorization | PENDING |
| H06 | Invoke installed share extension from Maps/Safari/Photos; save/import once, terminate/reopen, switch owner during retry; populate widget and test app-group/privacy/lock-screen behavior; cold/warm first-party links | Installed signed app + actual extensions; decoding a route or seeding an image does not establish handoff | PENDING |
| H07 | Perform native share/export and cancel/dismiss, including iPad popover anchoring; verify aggregate/private defaults, Friends warning and unavailable recipient access; inspect account export/delete/recovery UI only on disposable identities | Isolated QA identities; actual OS sheet/export, not preview alone | PENDING |
| H08 | Enter and edit Cafe drink/caption, Home name/recipe fields, Elsewhere setting and search; use visible Done/Return/dismissal, verify keyboard gone and next action reachable without lost text or dock drift; spoken VoiceOver/XXXL/Reduce Motion | Compact Simulator and connected phone for real keyboard/screen-reader acceptance | PENDING |

Coverage caveats that must remain visible:

- Seven legacy UI cases are unconditional `XCTSkip`: guest-shell/auth prompt,
  timed Home completion, audience/draft restoration, Home reflection reopen,
  Feed detail, photo failed-save/retry, and authentication interruption. Their
  names and skip reasons are in the manifest. The three Home recipe journeys
  do not replace those failure/retry/authentication checks.
- The variable name “Elsewhere cortado” in the Cafe-session test is not an
  Elsewhere-context journey; that helper still starts from a Saved cafe.
- The typing test inserts newline characters but never asserts a visible keyboard
  Done action or keyboard disappearance. It cannot close the keyboard-obstruction
  feedback report by itself.
- People recap/editor preview screenshots are not friend requests, collaboration,
  social mutation or safety UI acceptance. There are native and hosted contracts,
  but dedicated current-client walkthroughs are still needed.
- `testMugshotUITestsLaunchTests/testLaunch` has no fixture flag and no functional
  assertion. Its screenshot alone is not normal launch/account readiness.
- `MugsyLiveBackendAcceptanceUITests/testOwnerHasTwoInlineNotificationChoices`
  intentionally skips Simulator and requires explicit per-run hardware approval;
  it is read-only and does not accept toggle delivery or APNs.

## Test-maintenance finding INFRA-001

Source inspection found two stale onboarding tests. The first expected nine
first-launch screens although `MugshotFirstLaunchStep` and its native contract
contain eight. The second expected old tour titles and the first-sip choice
immediately after Journal, although current source uses a ten-step plan with a
Maps-share tour stop before the first-sip action.

The test-only repair retains progression, skip/account choice, privacy copy,
personalization, selected-tab and guided-composer assertions; it updates the
first test name/count to eight and the live tour headers/messages/routes to
current source. No product behavior was changed. Swift syntax parsing and scoped
whitespace checks passed. At that source-inspection checkpoint, **no runtime RED
or runtime PASS was claimed from the mismatch or static checks**. The later
primary baseline passed the eight-screen and Skip journeys. The signed-in
design preview failed its presentation handoff; the distinct DEBUG source cause
and original pending fix are recorded in [UI_MAINTENANCE.md](UI_MAINTENANCE.md).
The later tour passed at `e2414bc` in the deterministic run; its DEBUG-only boundary
remains.

## Native fixture/expectation maintenance INFRA-002–005

The parent's initial full native coverage bundle,
`.codex/testflight-readiness-2026-11-30/native-unit-coverage.xcresult`, executed
**624 cases: 618 passed, five failed, one intentional hosted-configuration skip**.
The five failures were independently read from `xcresulttool get test-results
summary`; that failed bundle is preserved. The parent separately confirmed all
43 newly introduced regression cases passed within it. Neither statement makes
the overall run green.

| Finding | Original failure | Authority checked before changing the test | Test-only repair / retained guarantees | Follow-up |
| --- | --- | --- | --- | --- |
| INFRA-002 | `AuthSessionIdentityTests/successfulSignInRetainsTheSameCurrentIdentity()` returned a nil current SDK identity; parent diagnostics identified unsigned-host Keychain status `-34018` | The synthetic test uses an inert URLProtocol and never needs real Keychain; existing `HostedHomeAuthStorage` already isolates unsigned test sessions in memory. Production `SupabaseClientProvider` storage remains unchanged. | Use a fresh locked in-memory `AuthLocalStorage`; retain matching user ID, current SDK identity and stored-session assertions. This does not establish physical-device Keychain acceptance. | PASS — native-ui-maintenance |
| INFRA-003 | `HomeWorkbenchTests/homeDraftRestoresItsExactWorkbenchStage()` expected progress 2, observed 1 | `HOME_RECIPES_IMPLEMENTATION.md` defines Setup 1, Capture 2, Reflection 3, Saved 4 with adaptive Make unnumbered. `HomeWorkbenchPhase` maps legacy `.brew`/`.actuals` to the setup segment; the composer treats both as Make. | Expect current progress 1 while retaining exact `.actuals` and `.createNewVersion` durable round trips. | PASS — native-ui-maintenance |
| INFRA-004 | Two `ProfileEditorialAtlasTests` cases expected the old invitation metadata title | The brand kit requires exact app-derived assets/copy; `ProfileShareContent.linkMetadataTitle` currently owns `Add me on Mugshot · @...`, while its share message remains `Add me on Mugshot — @...`. | Update only the two metadata-title expectations; retain published-row photo selection, private-field exclusions, artwork/message items and canonical URL assertions. | PASS — native-ui-maintenance |
| INFRA-005 | `testMugshotTests/mapPinsMergeCompletedLogsWithActiveSavedCafes()` expected `.sip`, observed `.mugshot` | Personal `MapPinScoreResolver.resolve` explicitly uses `personalMugshotAverage`; source documents completed-Mugshot scoring, preferring the V3 combined score with legacy overall fallback. Adjacent focused coverage distinguishes this from the Friends Sip/Cafe fallback. | Expect personal `.mugshot` while retaining two logged visits, 4.5 average, active saved cafe without a score, and inactive-cafe exclusion. | PASS — native-ui-maintenance |

These are bounded test-fixture/expectation repairs, not production behavior
changes. No assertion was removed to hide a failure. Their four whole-suite
selectors are in `native_test_maintenance.focused_suite_selectors` in the
manifest. The later `native-ui-maintenance.xcresult` at `ff5fad9` resolved all
five native findings: 623 native passes and one intentional hosted skip, alongside
two UI passes and five UI failures. The native subset is GREEN; the containing
batch remains failed. Its separate explicit QA native Home pass is recorded above.

## Final release evidence boundary

The final Release build at `68a81eb` and all four signed package/profile/resource
checks pass. Final full-static at `a43efc5` passes 16/0/1. The latest compact
follow-up at `68a81eb` retains one failed method for one anonymous Journal
TextClipped diagnostic; Saved XXXL and Map/Feed/Saved stages pass. Draft PR #126
had Static checks GREEN at the earlier `6898eef` checkpoint, with no reviews or
conversations; final-push CI remains separate from runtime and physical gates.
Current physical installation is build 28 from `727a3ec`, with
54-file pre-install backup and successful installation only. Post-install copying
failed after CoreDevice lost its connection; no candidate launch or preserved-data
comparison has been credited. Normal motion, real permissions, extension and
system handoffs require their named physical observations. **Keep HOLD until
essential connected-device acceptance is complete and the Journal diagnostic is
dispositioned with evidence. No archive, export,
upload, group assignment or TestFlight acceptance is credited here.**
