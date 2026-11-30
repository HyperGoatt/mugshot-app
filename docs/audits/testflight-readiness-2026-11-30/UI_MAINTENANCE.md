---
document_type: historical
status: in-progress
---

# Native and UI test maintenance — 0.5.3 (28)

**Follow-up recorded:** all five native maintenance failures passed in the later
623-pass native run (one opt-in hosted skip). Guided Home/batch resume and exact
Harborlight Undo also passed. Five UI cases still failed; their actual screens
and the subsequent focused source fixes are preserved in
[UI_RECOVERY_TDD.md](UI_RECOVERY_TDD.md). The initial pending states below retain
the original checkpoint chronology; they are not the latest native outcome.

**Current follow-up: PENDING GREEN.** The failed baseline bundles are preserved.
Source inspection and corrected assertions do not establish runtime success.
The parent audit owns every build and Simulator run; this lane made no device,
backend, archive or upload changes. The exact rerun selectors are in
[RUNTIME_SELECTORS.json](RUNTIME_SELECTORS.json), under `ui_test_maintenance` and
`native_test_maintenance`.

## Baselines actually executed

| Run | Actual result | Evidence |
| --- | --- | --- |
| Full native coverage | 624 executed: 618 passed, five failed, one intentional hosted-configuration skip | `.codex/testflight-readiness-2026-11-30/native-unit-coverage.xcresult` |
| Consolidated primary UI | 35 executed: 28 passed, seven failed, zero skipped; iPhone 17 Pro Simulator, iOS 27.0 | `.codex/testflight-readiness-2026-11-30/primary-ui.xcresult`; `primary-ui-summary.json` |

The parent separately confirmed that all 43 newly introduced regression cases
passed within the native baseline. That does not make the full native run green.
The primary UI summary and exported attachment manifest were read directly.
Video frames were extracted locally for inspection; no missing screenshot or
unexecuted assertion is credited as evidence.

The primary UI build includes the test-only onboarding count/route reconciliation
made before that run. Its eight-screen and Skip journeys passed; the signed-in
preview reached personalization and then failed to hand off to the tab tour.
The original nine-screen/old-route mismatch was a source-inspection finding,
not an independently executed runtime RED.

## Five UI setup/selector repairs

| Case | Classification and evidence | Authority and retained guarantees |
| --- | --- | --- |
| `HomeRecipesJourneyUITests/testEveryTemplateSavesIndependentlyAndLogsWithoutRequiredFeedback` | Stale selector. Failure hierarchy exposes `home.recipe.template.preparation`; `.coffee` does not exist. | `HomeRecipeTemplateChooser` excludes the legacy decode-only Coffee case. [Home implementation](../../HOME_RECIPES_IMPLEMENTATION.md) defines Preparation, Component, Complete drink and Blank. The test still saves six independent examples, checks version 1 and exact names, and logs each privately without required photo/rating. It now selects Preparation for the three method examples and reuses the stable method picker helper. |
| `HomeRecipesJourneyUITests/testGuidedPourOverAndColdBrewBatchResume` | Same stale Coffee selector, before the actual guided/batch assertions execute. | Only the two template selectors change. Bloom, cumulative 60/180/300 g, finish, cold-brew readiness, exact named batch resume, unrated save and serving action remain required. No claim is made that these downstream assertions passed in the failed baseline. |
| `LogASipV3CentralHomeUITests/testCompactCriteriaInteractionsAndSipToCafeHandoff` | Stale entry/setup. Screenshot and hierarchy show a fresh central Add composer and **Resume draft, 2 available**, rather than the seeded Reflection screen. Source also identifies obsolete `orange-balance` and global `30 ideas` expectations, which the baseline did not reach. | Current product intent makes central Add fresh; restoration is explicit. The test now resumes the named **Iced Orange Creamsicle** fixture, including the picker when multiple drafts exist. It checks current Flavor balance and the preparation-specific 12–18 suggestion range already required by native domain tests. Body rating, importance changes, pin changes, confirmed removal, Cafe handoff, Atmosphere importance and the unchanged 21 Cafe ideas remain required. |
| `MugsyReminderUITests/testJournalReminderFlowsWithContentAndLeavesHeadersClear` | Wrong scroll target. Baseline log resolves `app.scrollViews.firstMatch` to `feed.refresh.scroll` while Journal is active. The captured Journal image places the reminder below its header. | `ProfileJournalView` owns the reminder inside Journal's ScrollView/LazyVStack. The test now finds the scroll ancestor containing `mugsy.journal.card` and requires it to be hittable. The original movement threshold, visible headers, usable Feed search and no reminder on Feed remain unchanged. |
| `SavedCafeRedesignUITests/testSavedSearchCategoriesAndUndo` | Incomplete action delivery, not established Undo-persistence loss. Actual video keeps the search keyboard open over the bottom feedback; the log records Undo's computed hit point `{-1, -1}`. The old post-Undo assertion accepted any other favorited cafe. | The test submits search before mutation and requires the keyboard to disappear. It isolates exact Harborlight fixture `00000000-0000-4000-8010-000000000101`, requires one matching Favorite action and hittable Undo, then asserts that exact card's Favorite state before and after relaunch. Want to Try, Cedar search and negative filtering checks remain. Search dismissal and persistent Undo remain pending runtime; a dismissal failure will expose the keyboard reachability gap rather than bypass it. |

No assertion is deleted to turn a failed result into a pass. The two Home cases
and Criteria case stopped before much of their downstream coverage; the parent
must execute those paths after the setup repairs.

## Confirmed DEBUG presentation defect

`MugshotOnboardingUITests/testCaptureEverySipOnboardingToursTheRealAppAndStartsGuidedSip`
provides actual runtime RED for the design fixture. The failure hierarchy and
video remain at personalization **3 of 10** after **Tour the app**.

The state trace in `MainTabView` is deterministic:

1. `presentOnboardingDesignQAIfNeeded` marks `didPresentOnboardingDesignQA` and
   schedules its single presentation.
2. `beginProductTour` sets `showsSignedInOnboarding = false` and selects Map.
3. The presentation binding still evaluates true because its second operand,
   `requiresSignedInOnboarding`, unconditionally returns true for the QA flag.
   The cover stays above the selected Map and its tour overlay.

The parent approved the minimal fix: within the existing `#if DEBUG` branch,
return `!didPresentOnboardingDesignQA`. The preview owns one delayed presentation;
its explicit state can then dismiss or reopen the cover for Back navigation.
No Release requirement is enabled: Release still returns false. The existing
privacy, goal selection, all tour stops/tab selections, Maps-share education and
guided-composer checks are retained for GREEN.

UI01–UI03 are **DEBUG design-preview acceptance**, not proof that Release
automatically presents onboarding or that a real authenticated session works.
This boundary is recorded in the selector manifest and test source.

## Native fixture/expectation repairs

These four files are test-only maintenance of five baseline failures. The
current owning source and living product/brand contracts were checked before
changing expectations; production behavior and security storage are untouched.

| Exact native case | Repair and preserved semantics |
| --- | --- |
| `AuthSessionIdentityTests/successfulSignInRetainsTheSameCurrentIdentity()` | Replace unsigned-host Keychain dependence (`-34018` in parent diagnostics) with isolated, locked in-memory `AuthLocalStorage`, as existing hosted tests already do. Preserve the inert URLProtocol, unique storage key, successful sign-in, same current user identity and stored-session checks. This does not accept real device Keychain behavior. |
| `HomeWorkbenchTests/homeDraftRestoresItsExactWorkbenchStage()` | Expect current V3 Setup segment 1 for legacy `.actuals`/Make; retain exact `.actuals` and `.createNewVersion` decoding. The documented flow numbers Setup 1, Capture 2, Reflection 3 and Saved 4; adaptive Make is unnumbered. |
| `ProfileEditorialAtlasTests/profileShareContentUsesOnlyProfilePublishedRowsAndPublicDisplayFields()` | Use canonical metadata title `Add me on Mugshot · @dairiequeen`; retain published-only photos and public-field/private-field exclusions. The separate share-message em dash remains unchanged. |
| `ProfileEditorialAtlasTests/profileSharePackageIncludesArtworkMarketingCopyAndCanonicalLink()` | Same title correction; retain artwork items, marketing message and exact canonical link. No new brand copy is introduced. |
| `testMugshotTests/mapPinsMergeCompletedLogsWithActiveSavedCafes()` | Expect current personal `.mugshot` source from `MapPinScoreResolver`; retain completed-log average/count, active saved cafe merge, unrated saved cafe and inactive exclusion. Friends' Sip/Cafe fallback is a separate source contract. |

## Separate Cafe Session contract investigation

The seventh primary failure, UI13, belongs to
[UI_CONTRACT_RECONCILIATION.md](UI_CONTRACT_RECONCILIATION.md). Its initial
expectation of automatic completed-session restoration conflicts with the
current fresh central Add decision. This lane does not change its test or
`SipComposerView`, and does not classify that original failure as proven durable
continuation loss. The release agent owns explicit-resume acceptance.

## Verification and checkpoint state

- Scoped whitespace review passed for all six Swift files changed in this UI
  lane. All test names in the recommended manifest were checked against source.
- Native repairs previously passed syntax parsing and scoped whitespace review.
  The parent owns the next compile and focused native/UI execution.
- No current GREEN, coverage percentage, physical acceptance or TestFlight
  acceptance is claimed here. The failed bundles and their screenshots remain
  baseline evidence; the post-repair candidate is pending execution.
- No files in this maintenance lane are staged or committed. The parent has
  reviewed the DEBUG source change and will review final evidence before scoped
  checkpoint publication. The earlier place-import RED/GREEN commits remain
  separately recorded in [PLACE_IMPORT_TDD.md](PLACE_IMPORT_TDD.md).

Documentation impact: the five UI test repairs and native repairs have no
product-contract change. The one source change affects only DEBUG design-QA
presentation. The parent audit owns living release documentation/changelog
updates and the final repository documentation check.

## Later input-driver findings

The `accessibility-edges.xcresult` run retained two synthetic batched-input
failures. Map received `Mugs` after `typeText("Mugshot")`. The Elsewhere Journal
retained the newly published private entry after relaunch, but its saved name
was `Releaain matcha`, not the complete authored `Release train matcha` that the
test expected. The hierarchy showed one Journal entry and the correct authored
caption; this was not evidence of a lost save.

The focused tests now send characters individually, matching the existing
reliable typing pattern, and assert the entire field value before advancing.
They do not retry or repair missing characters, weaken the expected string,
change search/publication logic, or establish fast physical keyboard acceptance.
The failed bundles remain evidence. Exact physical input and current rerun
results belong in the final runtime record.

## Compact large-text card tap

The later compact run's Saved XXXL case failed to open a cafe because XCTest
placed its automatic center tap at `(187.5, 592.5)`, inside the floating central
Add control. The cafe's tall open-button frame was `(30, 518, 315, 787)`; the
window-clipped midpoint was obscured by that bar. The failure hierarchy shows
a fresh composer with Choose a cafe, matching that delivered central Add tap.
It does not demonstrate a cafe-navigation defect, and the shared icon button
is not used by this card.

The case now scrolls the Saved collection until an interior point of the cafe
photo is above the floating bar, checks its bounds and taps that visible point.
It retains the same detail-sheet and favorite/large-text assertions. The failed
bundle is `.codex/testflight-readiness-2026-11-30/compact-final.xcresult`;
the synthesized event is
`compact-final-attachments/7EE1686B-7BEC-4AA8-B134-6C9DD1B52153`.
