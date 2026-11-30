---
document_type: historical
status: in-progress
---

# Runtime acceptance matrix — candidate 0.5.3 (28)

**Initial plan state: PENDING. Primary baseline: 28 PASS / 7 FAIL / 35, zero
skips. Post-repair acceptance: PENDING.** This source-grounded execution map
targets current main plus the readiness hardening branch, excludes the
held draft stack, and credits no older installation or screenshot as acceptance
of build 28. The parent audit owns all builds, runtime, hosted probes and hardware
work. Record the final source commit, built configuration and installed version
with the results before changing a row to PASS.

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
in [UI_MAINTENANCE.md](UI_MAINTENANCE.md). The six repaired-case selectors remain
PENDING GREEN; the separate UI13 contract investigation is linked there.

UI01–UI03 enter through explicit **DEBUG design-QA flags**. They establish
component or preview-to-shell behavior only. `requiresSignedInOnboarding` remains
false in Release, and these tests do not establish a real authenticated-session
or normal Release onboarding journey.

The follow-up maintenance bundle executed 631 cases: **623 native passes, one
opt-in hosted skip, two UI passes and five UI failures**. The five old native
fixture/expectation failures are GREEN. Guided Home/batch resume and exact
Harborlight Undo passed. The remaining UI failures led to the focused recovery
work in [UI_RECOVERY_TDD.md](UI_RECOVERY_TDD.md), whose 23 new native cases and
source fixes remain PENDING GREEN. This failed run is retained as
`.codex/testflight-readiness-2026-11-30/native-ui-maintenance.xcresult`.

## Eight audit areas

All states below start **PENDING**. The existing focused ownership and analytics
RED/GREEN reports remain separately indexed; this matrix does not infer current
candidate-wide acceptance from them.

| Area | Primary UI coverage | Native evidence to execute or reuse explicitly | Hosted / hermetic coverage | Remaining runtime boundary |
| --- | --- | --- | --- | --- |
| A1 — Launch, identity and onboarding | UI01–UI03, UI06 | `MugshotOnboardingTests`; `AuthSessionIdentityTests`; `AccountScopedLocalStateTests` | `check-backend-trust-remote.mjs`; account lifecycle/security SQL | Normal launch; actual sign-in/callback, session restore, profile setup, sign-out and account switch remain outside synthetic onboarding. H01–H02. |
| A2 — Cafe/Home/Elsewhere composer, media, publication and recovery | UI07–UI15 | `LogASipV3DomainTests/elsewhereRoundTripsThroughTheBackendContextValue()`; `PendingVisitRecoveryTests/interruptedPhotoBatchResumesOnlyUnfinishedObjectsAfterReload()`; `PendingVisitOutboxTests`; `AutomaticSipRecoveryCoordinatorTests` | `check-backend-trust-remote.mjs`; `visit_insert_contract.sql`; private-photo Storage contracts | Elsewhere context, real Photos/camera permissions and interrupted publication need dedicated walkthroughs; banner preview is presentation evidence. H03. |
| A3 — Home recipes, Journal and Weekly Pour | UI08, UI16–UI22 | `HomeRecipeWorkspaceTests`; `WeeklyPourDataSourceTests`; optional hosted native Home test | `check-home-remote.mjs`; Home, recipe confidentiality/versioning and canonical Journal SQL | Actual account/remote Home transport, repeated recipe reuse and native share export remain distinct from local/preview journeys. H03, H07. |
| A4 — Feed, People, collaboration and safety | UI04, UI12, UI15, UI33–UI35 | `PeopleDiscoveryTests`; `CollaborativeCafeListTests`; `SocialSafetyStoreTests`; `SipDetailPresentationTests/neutralLikeControlUsesThumbAndPreservesExplicitReactionGlyphs()` | `check-people-discovery-remote.mjs`; `check-backend-trust-remote.mjs`; social/list/block/report contracts | No current automated UI path accepts invitations, manages collaboration or completes report/block flows. Use disposable identities and record those manual/automated walkthroughs. H02. |
| A5 — Map, Saved and cafe identity | UI10–UI13, UI23–UI27 | `CafeExperienceDomainTests`; `SavedCafeLibraryTests`; `AdaptiveMapClusteringTests`; account-scoped Map snapshot test | Backend-trust cafe admission; discovery, cafe-session and Saved-access SQL | Real location authorization/denial, accuracy and Map-to-lock ownership remain hardware checks. UI fixtures do not prove live cafe providers. H04. |
| A6 — Activity, reminders, preferences and notification lifecycle | UI28–UI33 | `ActivityInboxStoreTests`; `NotificationGroupsCoordinatorTests`; `NotificationForegroundInboxTests`; `NotificationDeviceCoordinatorTests`; `MugsySmartReminderTests` | Activity/group/Mugsy hermetic contracts and real PostgreSQL concurrency checks; Activity delivery SQL | Real registered-device ownership, APNs environments, extension artwork, cold taps, badges, revoked permission and global SHADOW remain separate. H05. |
| A7 — Privacy, ownership, account lifecycle and system entry points | UI15, UI22, UI28–UI32 | `PendingPlaceImportCoordinatorTests`; `MugshotShareTests`; `AccountDataLifecycleTests`; `MugshotAnalyticsTests`; `testMugshotTests/widgetAndShortcutDeepLinksUseOneKnownRouteContract()` | `check-account-deletion-remote.mjs`; `check-home-remote.mjs`; export/deletion/public-link/RLS SQL | Native share extension, widgets, universal-link OS handoff, account deletion/export UI and protected upgrade preservation require explicit runtime evidence. H01, H06–H07. |
| A8 — Accessibility, keyboard, navigation, performance and compatibility | UI04–UI05, UI34–UI35 plus supplemental sets | `BatteryLifecycleTests`; `AutomaticSipRecoveryCoordinatorTests/homeWorkspaceRecoveryRunsOncePerTrigger()`; `ProtectedImageStoreTests`; `MugshotPullRefreshTests` | Static asset/brand checks and bounded lifecycle contracts; no SQL substitute for hardware | Done-keyboard usability, spoken VoiceOver, compact/iPad layout and idle/Map-to-lock performance remain distinct gates. H04, H08. |

The manifest contains concrete native case identifiers for these mappings. Full
suite selectors are execution recommendations, not a requirement to rerun already
passing equivalent evidence without a relevant change or unresolved uncertainty.

## Consolidated iOS 27 batch

Run the following 35 distinct cases as one prepared session. All are **PENDING**
until the parent records their outcomes. `production_shell_fixture` means real
shell/navigation with fictional local data; `production_component_fixture` means
production onboarding without actual authentication; `isolated_preview_fixture`
means a production component with injected preview services.

| ID | Exact XCTest selector | Boundary | Initial state |
| --- | --- | --- | --- |
| UI01 | `testMugshotUITests/MugshotOnboardingUITests/testFirstLaunchMarketingOnboardingShowsAllEightApprovedScreens` | `production_component_fixture` | PENDING |
| UI02 | `testMugshotUITests/MugshotOnboardingUITests/testFirstLaunchSkipJumpsToAccountChoice` | `production_component_fixture` | PENDING |
| UI03 | `testMugshotUITests/MugshotOnboardingUITests/testCaptureEverySipOnboardingToursTheRealAppAndStartsGuidedSip` | `production_shell_fixture` | PENDING |
| UI04 | `testMugshotUITests/testMugshotUITests/testRepeatedTabSwitchingKeepsJournalInteractive` | `production_shell_fixture` | PENDING |
| UI05 | `testMugshotUITests/testMugshotUITests/testPlainTextSearchAndDrinkNameRemainResponsive` | `production_shell_fixture` | PENDING |
| UI06 | `testMugshotUITests/testMugshotUITests/testJournalAccountMenuOpensSettings` | `production_shell_fixture` | PENDING |
| UI07 | `testMugshotUITests/LogASipV3CentralHomeUITests/testCentralAddHomeOpensSetupFirstInsideComposer` | `production_shell_fixture` | PENDING |
| UI08 | `testMugshotUITests/LogASipV3CentralHomeUITests/testHomeQuickLogSavesAnUnratedPrivateSipInTwoInputSurfaces` | `production_shell_fixture` | PENDING |
| UI09 | `testMugshotUITests/LogASipV3CentralHomeUITests/testPopulatedSetupKeepsOneWideAddPhotosControlAndAccessibleRemoval` | `production_shell_fixture` | PENDING |
| UI10 | `testMugshotUITests/LogASipV3CentralHomeUITests/testNormalAddSelectsSavedCafeWithoutLosingSetup` | `production_shell_fixture` | PENDING |
| UI11 | `testMugshotUITests/LogASipV3CentralHomeUITests/testCompactCriteriaInteractionsAndSipToCafeHandoff` | `production_shell_fixture` | PENDING |
| UI12 | `testMugshotUITests/testMugshotUITests/testSavedCafeEntryPointPreselectsCafeAndReopensSip` | `production_shell_fixture` | PENDING |
| UI13 | `testMugshotUITests/testMugshotUITests/testCafePulseKeepsTwoTruthsAndRestoresAddAnotherAfterRelaunch` | `production_shell_fixture` | PENDING |
| UI14 | `testMugshotUITests/testMugshotUITests/testPublishedRecoveryBannerIsTruthfulAndDismissible` | `isolated_preview_fixture` | PENDING |
| UI15 | `testMugshotUITests/testMugshotUITests/testEditorialPourDisclosuresAndSafeVisitContext` | `isolated_preview_fixture` | PENDING |
| UI16 | `testMugshotUITests/HomeRecipesJourneyUITests/testEveryTemplateSavesIndependentlyAndLogsWithoutRequiredFeedback` | `production_shell_fixture` | PENDING |
| UI17 | `testMugshotUITests/HomeRecipesJourneyUITests/testGuidedPourOverAndColdBrewBatchResume` | `production_shell_fixture` | PENDING |
| UI18 | `testMugshotUITests/HomeRecipesJourneyUITests/testCompleteDrinkLinksAndPreparesAReusableComponent` | `production_shell_fixture` | PENDING |
| UI19 | `testMugshotUITests/WeeklyPourUITests/testCompleteStoryCaptionArchiveAndPrivateSharePreview` | `isolated_preview_fixture` | PENDING |
| UI20 | `testMugshotUITests/WeeklyPourUITests/testQuietWeekHasImmediateExitAndJournalInvitation` | `isolated_preview_fixture` | PENDING |
| UI21 | `testMugshotUITests/WeeklyPourUITests/testPhotoFreeAndUnratedWeeksRemainHonest` | `isolated_preview_fixture` | PENDING |
| UI22 | `testMugshotUITests/WeeklyPourUITests/testAllPrivateShareStartsEmptyUntilExplicitInclusion` | `isolated_preview_fixture` | PENDING |
| UI23 | `testMugshotUITests/SavedCafeRedesignUITests/testSavedDetailAndMapHandoff` | `production_shell_fixture` | PENDING |
| UI24 | `testMugshotUITests/SavedCafeRedesignUITests/testSavedSearchCategoriesAndUndo` | `production_shell_fixture` | PENDING |
| UI25 | `testMugshotUITests/MapSearchRecentUITests/testLogASipRecentSelectsCafeInOneTapWithoutLosingSetup` | `production_shell_fixture` | PENDING |
| UI26 | `testMugshotUITests/DiscoveryMapUITests/testForYouCardListAndScopeSelectorKeepMapAsTheDiscoveryHome` | `production_shell_fixture` | PENDING |
| UI27 | `testMugshotUITests/AdaptiveMapClusteringUITests/testAdaptiveMapKeepsPinsVisibleAndRevealsRatingsWhenClose` | `production_shell_fixture` | PENDING |
| UI28 | `testMugshotUITests/ActivityInboxUITests/testBellOpensMixedActivityAndReadAllNeverOpensAReminder` | `isolated_preview_fixture` | PENDING |
| UI29 | `testMugshotUITests/ActivityInboxUITests/testWeeklyReminderOpensItsOriginalWeek` | `isolated_preview_fixture` | PENDING |
| UI30 | `testMugshotUITests/ActivityInboxUITests/testUnavailableReminderExplainsAndOffersJournal` | `isolated_preview_fixture` | PENDING |
| UI31 | `testMugshotUITests/MugsyReminderUITests/testTwoInlineTogglesSaveIndependentlyWithoutAdvancedControls` | `isolated_preview_fixture` | PENDING |
| UI32 | `testMugshotUITests/MugsyReminderUITests/testFailedToggleShowsConfirmedChoiceAndRetries` | `isolated_preview_fixture` | PENDING |
| UI33 | `testMugshotUITests/MugsyReminderUITests/testJournalReminderFlowsWithContentAndLeavesHeadersClear` | `production_shell_fixture` | PENDING |
| UI34 | `testMugshotUITests/MugshotPullRefreshUITests/testPullShowsOneMugsyLoadingRegionThenFinishes` | `isolated_preview_fixture` | PENDING |
| UI35 | `testMugshotUITests/MugshotPullRefreshUITests/testFailedRefreshPreservesFeedAndDoesNotCelebrate` | `isolated_preview_fixture` | PENDING |

## Separate compact, tablet and older-OS checks

- **Compact iPhone, iOS 27:** run `compact_large_text` from the manifest on the
  smallest supported available phone. Its Saved, Weekly Pour and notification
  cases explicitly set accessibility XXXL; Weekly Pour and refresh also exercise
  Reduce Motion. Recheck composer typing/keyboard dismissal with the smaller
  viewport. Retain reachability and focus evidence, not only screenshots.
- **iPad, iPadOS 27:** run the five `ipad` selectors. The app and extensions declare
  device family `1,2`, so include split/landscape layout, modal dismissal and a
  real native share/export popover. The Weekly Pour test opens a share preview;
  it does not press its native export action.
- **Older supported OS:** the deployment floor is iOS 18.5. Run the four
  `minimum_os` selectors on that runtime when installed and inspect a normal
  inert-config launch. If unavailable, record the precise availability gap;
  another OS cannot be credited as minimum-OS acceptance. An available iOS 26.x
  smoke is additional compatibility evidence, not a substitute for required
  iOS 27 or minimum-OS evidence.
- The six `additional_component_edges` selectors cover single-sip Weekly Pour,
  unavailable preferences, Map-recent return, cafe-link return, and focused
  accessibility audits. Use them for remaining gaps or relevant failures. A
  framework accessibility audit does not establish spoken VoiceOver acceptance.

## Hosted probes and safety prerequisites

| Probe | Actual entry point / interface | What it establishes | Initial state |
| --- | --- | --- | --- |
| Full hosted contracts | `qa/pglite/run-remote-contracts.mjs`, normally through `scripts/verify-supabase-qa.sh <QA branch ID>` | Identified non-production branch, inactive cron and deterministic SQL/RLS contracts | PENDING |
| Backend trust | `node qa/pglite/check-backend-trust-remote.mjs <QA branch ID> <expected QA ref>` | Real Auth, explicit profile identity, People/block filtering, cafe admission, publication, visibility and owner export | PENDING |
| Native Home backend | `node qa/pglite/check-home-remote.mjs <QA branch ID> <expected QA ref>` | Real Auth/API/Storage, six templates, owner isolation, CAS/idempotency, private media and explicit recipe publication | PENDING |
| People backend | `node qa/pglite/check-people-discovery-remote.mjs <QA branch ID> <expected QA ref>` | Selected-contact and invitation service contracts under explicit QA preferences and disposable identities | PENDING |
| Deletion backend | `node qa/pglite/check-account-deletion-remote.mjs <QA branch ID> <expected QA ref>` | Disposable account deletion worker/session/recovery paths with QA-only secret and analytics erasure disabled | PENDING |
| Native hosted Home | `testMugshotTests/HomeRecipeHostedIntegrationTests/testNativeWorkspaceMediaAndConflictRecoveryAgainstIsolatedBackend` | Actual iOS SDK workspace/media/conflict integration, only with explicit QA environment credentials | PENDING; XCTSkip without configuration is not PASS |

The branch fixture refuses the production project, validates API/SQL target
identity and requires disabled schedules. The deletion harness changes QA-only
secrets; its execution belongs to the parent's already authorized disposable
backend lane. Never run these commands against production or place credentials
in this report/manifest. Mugsy/group/Activity concurrency harnesses are separate
local PostgreSQL evidence and must not be mislabeled as APNs or production proof.

## Explicit gaps and hardware acceptance

| ID | Required observation | Environment / boundary | Initial state |
| --- | --- | --- | --- |
| H01 | Back up app/shared data, install build 28 in place, verify launch/version and preserved owner content; retain exact source/signing receipt | Connected owner iPhone; no uninstall/reset of preserved data | PENDING |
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
and pending fix are recorded in [UI_MAINTENANCE.md](UI_MAINTENANCE.md).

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
| INFRA-002 | `AuthSessionIdentityTests/successfulSignInRetainsTheSameCurrentIdentity()` returned a nil current SDK identity; parent diagnostics identified unsigned-host Keychain status `-34018` | The synthetic test uses an inert URLProtocol and never needs real Keychain; existing `HostedHomeAuthStorage` already isolates unsigned test sessions in memory. Production `SupabaseClientProvider` storage remains unchanged. | Use a fresh locked in-memory `AuthLocalStorage`; retain matching user ID, current SDK identity and stored-session assertions. This does not establish physical-device Keychain acceptance. | PENDING GREEN |
| INFRA-003 | `HomeWorkbenchTests/homeDraftRestoresItsExactWorkbenchStage()` expected progress 2, observed 1 | `HOME_RECIPES_IMPLEMENTATION.md` defines Setup 1, Capture 2, Reflection 3, Saved 4 with adaptive Make unnumbered. `HomeWorkbenchPhase` maps legacy `.brew`/`.actuals` to the setup segment; the composer treats both as Make. | Expect current progress 1 while retaining exact `.actuals` and `.createNewVersion` durable round trips. | PENDING GREEN |
| INFRA-004 | Two `ProfileEditorialAtlasTests` cases expected the old invitation metadata title | The brand kit requires exact app-derived assets/copy; `ProfileShareContent.linkMetadataTitle` currently owns `Add me on Mugshot · @...`, while its share message remains `Add me on Mugshot — @...`. | Update only the two metadata-title expectations; retain published-row photo selection, private-field exclusions, artwork/message items and canonical URL assertions. | PENDING GREEN |
| INFRA-005 | `testMugshotTests/mapPinsMergeCompletedLogsWithActiveSavedCafes()` expected `.sip`, observed `.mugshot` | Personal `MapPinScoreResolver.resolve` explicitly uses `personalMugshotAverage`; source documents completed-Mugshot scoring, preferring the V3 combined score with legacy overall fallback. Adjacent focused coverage distinguishes this from the Friends Sip/Cafe fallback. | Expect personal `.mugshot` while retaining two logged visits, 4.5 average, active saved cafe without a score, and inactive-cafe exclusion. | PENDING GREEN |

These are bounded test-fixture/expectation repairs, not production behavior
changes. No assertion was removed to hide a failure. Their four whole-suite
selectors are in `native_test_maintenance.focused_suite_selectors` in the
manifest. Swift syntax parsing and scoped whitespace checks passed; the parent
owns the native rerun after its UI batch. All five follow-up states remain
**PENDING GREEN** until that rerun supplies actual evidence.
