---
document_type: historical
status: snapshot
date: 2026-11-30
---

# Cafe Session UI contract reconciliation

## Original failure: obsolete automatic-restoration expectation

The primary UI batch completed **35 cases: 28 passed, seven failed, zero skipped**. This investigation owns the Cafe Session case only. `testCafePulseKeepsTwoTruthsAndRestoresAddAnotherAfterRelaunch` successfully published a first cafe sip and found **Pour another one**. It then terminated the process, relaunched, tapped plain central Add and failed because it expected the completed Cafe Session to reopen automatically.

That expectation conflicts with the current product contract. Commit `10db1597` on August 26 changed central Add to create a fresh blank draft and retained recovery through explicit **Resume draft** or a Journal draft route. The same decision is recorded in [the changelog](../../CHANGELOG.md) and [the feedback ledger](../../TESTFLIGHT_FEEDBACK_LEDGER.md). The source comment in `SipComposerView.restoreDraftIfNeeded` states that rule explicitly.

The retained primary result is `.codex/testflight-readiness-2026-11-30/primary-ui.xcresult`. Its exported attachment manifest is `.codex/testflight-readiness-2026-11-30/primary-ui-attachments/manifest.json`. The failed case's hierarchy attachment `0934BC41-140F-4DBD-94CE-34732B94B3FA.txt` shows a fresh **Log a Sip**, **Resume draft**, an empty drink-name field and **Choose a cafe**. This is positive evidence of the fresh-Add contract, not proof that continuation storage was lost.

The completion-restoration helper still contains an older `explicitLaunchDraft == nil` path, while its startup caller now runs only for a non-nil explicit draft. Reversing the caller's condition would revive the obsolete automatic-restoration behavior. No such source change is made, and no dead-helper cleanup or held feature integration is part of this audit.

## Revised acceptance and separate explicit-resume hypothesis

The existing UI case retains its selector name and now exercises the supported path:

1. Publish the first cafe sip and explicitly choose **Pour another one**.
2. Prepare the second sip through Publish, retaining its own name/caption and shared cafe-session reference.
3. Terminate and relaunch, then assert central Add is fresh and does not show the previous completion.
4. Choose **Resume draft**, verify the persisted Publish step and exact second-sip caption, then publish that same draft.
5. Verify the Cafe Session can continue and both saved memories remain accessible from Journal.

Source tracing identifies a separate hypothesis worth this focused run. `addAnotherSipToCompletedSession` durably saves an `activeAdditionalSip` continuation. Secondary drafts carry a compact session reference instead of copying Cafe Pulse. A Journal route initialized with an explicit draft calls the continuation helper, which restores the matching `activeContinuationSession`; the visible Resume action currently assigns the draft/images without calling that helper. A completed resumed secondary sip may therefore lose its subsequent continuation action even while its stored session link is preserved.

This hypothesis is not classified as a reproduced product defect yet. The original failing case never reached explicit Resume or additional-sip publication. The revised test must run before any production fix. Fresh central Add, explicit owner-bound recovery, independent sip/cafe evidence and the existing schema remain mandatory.

## Evidence state

- Existing domain coverage `CafeExperienceDomainTests.cafeSessionContinuationSurvivesRelaunchAndExpires` proves isolated continuation persistence/expiry; it does not prove the visible Resume wiring.
- The revised UI case and this report pass scoped `git diff --check`.
- **PENDING, parent-owned:** focused revised-case runtime result and any necessary RED checkpoint before a source change.
- **NOT PERFORMED by this lane:** Xcode builds, Simulator interaction, backend mutation, Cafe Session production source changes or a commit for this reconciliation.

The obsolete expectation is repaired in the test contract. Cafe Session behavior is not declared fully accepted from this static investigation.
