---
document_type: historical
status: in-progress
---

# Focused UI recovery RED checkpoint

**RED established by actual Simulator execution; fix and GREEN pending.**
The parent-owned result
`.codex/testflight-readiness-2026-11-30/native-ui-maintenance.xcresult`
executed 631 cases: 623 native passes, one opt-in hosted skip, two UI passes and
five UI failures. The complete attachment manifest is
`.codex/testflight-readiness-2026-11-30/native-ui-maintenance-attachments/manifest.json`.
No build, Simulator, device or backend action was performed by this lane.

## Actual failures inspected before implementation

| Case | Actual failure state | Classification and intended guarantee |
| --- | --- | --- |
| Home every-template journey | Hierarchy `DC521AAB-5F67-4CDD-A27E-81401A3ACE31.txt` and the final video frame show **Draft unavailable** after direct recipe **Log a make**. | Confirmed direct-log route defect. A fresh attempt must arrive with its frozen preparation/name before autosave, without depending on a separately captured transient dictionary. Empty starts must not require persisted envelopes; durable state wins after autosave, and a new account must never resolve the old snapshot. The original direct action remains covered. |
| Cafe Session explicit Resume journey | The second sip resumes its exact Publish step and publishes successfully; final hierarchy `55A62586-EC68-44FA-BDFC-5487542E17A8.txt` shows completion without the continuation action. | Confirmed Resume wiring defect. Secondary drafts carry only a compact session reference. `resumeDraft` omits active-session restoration, so completion has no full session. Restore only its exact active additional-sip record; clear stale attachment, reject owner/cafe/session/draft/role mismatches, and never revive an old completion for fresh Add. |
| Signed-in design tour | The final frame visibly shows Map stop 4/10, while hierarchy `574EC443-CCDE-478D-BADA-A592C6F0D81B.txt` gives every heading/body/button the same **Mugsy says: ...** label. | The previous DEBUG handoff fix works. A separate container accessibility-label defect masks individual semantics. Preserve visible copy and each heading/action's existing label. Release onboarding remains disabled. |
| Compact criteria | Hierarchy `1F3C66E3-7CE6-4AB7-BEFA-DA88717D2616.txt` is already **How was the cafe?** after the test tried to tap Body importance. | Test action delivery. The partly visible control sits beneath the sticky primary footer; use the existing positioning helper for that control and Pin. Preserve importance/popover, pin, removal and handoff assertions. |
| Journal reminder scrolling | The reminder is inline; the short fixture fits within the viewport. The recorded gesture goes from `(201, 537)` to `(201, 337)`, then settles back. | Insufficient scrollable fixture, not a confirmed fixed overlay. Add the existing inert completed-visit seed so the real Journal document overflows; preserve the movement threshold, usable headers and no reminder on Feed. |

The guided pour-over/cold-brew resume journey and exact Harborlight search/Undo
journey passed this run. All five earlier native fixture/expectation failures are
now GREEN within the 623 native passes. Neither statement makes the overall
failed batch green.

## Test specification before source fixes

- `CafeSessionContinuationPolicyTests` adds durable exact-match restoration,
  guest isolation, known cafe aliases, fresh-Add rejection and thirteen mismatch
  boundaries. The parent will run the whole suite against the final policy.
- `HomeAttemptCaptureRouteTests` adds fresh/blank snapshots, durable precedence,
  account and guest isolation, and rejection of an unrelated fallback identity.
- These new native APIs are intentionally unimplemented at this checkpoint.
  No new native execution or compile-time RED is claimed. The executed UI REDs
  above establish the real route/wiring failures before implementation.
- Test-only footer positioning and the populated Journal seed are prepared;
  their outcome remains pending the parent's next focused UI run.

## Scope and checkpoint status

The parent approved narrow fixes in the continuation policy/resume helper,
Home capture-route value and tour accessibility container. No backend/schema,
production analytics, fresh central Add rule or visible brand copy changes are
part of these fixes. The parent owns living documentation and final runtime
verification. Source diffs will be reviewed before the GREEN checkpoint.

This report preserves the second failed batch independently from
[UI_MAINTENANCE.md](UI_MAINTENANCE.md) and the earlier
[Cafe Session contract reconciliation](UI_CONTRACT_RECONCILIATION.md).

## Implementation after the RED checkpoint

RED checkpoint: `f57787b`, reachable on `codex/testflight-readiness-audit`.
It contains only the two focused native specifications, test delivery repairs
and this evidence report; it contains no production fix. No new native RED was
claimed from the intentionally unimplemented APIs at that checkpoint.

The parent approved the following narrow source changes after inspecting the
failure evidence. They are implemented, awaiting source review and GREEN:

- `HomeAttemptCaptureRoute` carries a new make's initial snapshot in the actual
  navigation value. Its stable identity uses only attempt ID and captured local
  account scope. Resolution rejects another account, prefers a matching durable
  draft, and validates a fallback snapshot's ID. This removes the separate
  transient dictionary without creating empty persisted draft envelopes.
- `resumeDraft` restores its selected active Cafe Session after loading. The
  helper clears previous attachment and consults a pure policy that requires
  matching record/session/reference/draft owners, active draft ID, session ID,
  cafe identity, secondary role and session membership. The completion-revival
  fallback is removed so explicit Resume cannot revive an unrelated completion.
  Fresh central Add still starts fresh.
- The tour speech bubble no longer assigns one accessibility label to all its
  children. Visible copy, child headings and specific button labels remain.

The native suites contain **23 cases**: 17 continuation-policy cases and six Home
route cases. Their execution is parent-owned and still PENDING. No additional
full-suite run or coverage percentage is inferred from these specifications.

Scoped source review, `git diff --check` and the repository documentation check
passed during preparation. Production changes remain uncommitted until the
parent reviews the exact diff and records runtime GREEN.

## iPad switch action-delivery follow-up

The separate iPad layout batch completed **four passes and one failure**, zero
skips, in `.codex/testflight-readiness-2026-11-30/layout-ipad.xcresult`.
`MugsyReminderUITests/testTwoInlineTogglesSaveIndependentlyWithoutAdvancedControls`
timed out waiting for the first Reminders change. The actual recording and
`10-two-notification-toggles` screenshot leave both switches off without an error
or retry state. Snapshot `0B46220B-17B8-47C0-985C-D2BCFC1B26CD` identifies an enabled
Reminders switch row with frame `{{34,119.5},{676,35.5}}`, value `0`.

The synthesized event `722BA19B-E936-4CC7-BBA6-23DED4E6523C` taps
`(642.4,137.25)`, exactly 90% across that wide row. In the actual screenshot, the
native switch occupies approximately x=649–712 pt. The tap lands left of it.
This is an action-delivery finding, not a reproduced preference-service defect.

The test helper now taps 20 pt from the row's trailing edge, keeping that inset
constant across phone and iPad widths, and requires enabled/hittable state before
delivery. All initial states, independent changes, retained Friend activity state
and absence of advanced controls remain required. The same helper is used for
the existing retry case; its failure/retry assertions remain intact. No
production preference code changes. The iPad rerun remains **PENDING GREEN**.

## Mixed focused follow-up and normal-motion boundary

The source fixes were reviewed and committed as `0709934`. The later
`.codex/testflight-readiness-2026-11-30/focused-recovery-green.xcresult` is a
**failed/partial** result despite its filename: 66 recorded cases, 62 passes,
four reported failures and zero skips. The recorded outcomes include:

- The Home every-template direct-log journey, compact criteria journey and
  populated Journal reminder journey passed.
- Home route native boundaries and relevant domain consumers passed. One new
  continuation persistence test failed strict equality: it did return the right
  session, but the fixture used subsecond `.now` timestamps while the existing
  durable store encodes dates with whole-second ISO8601 precision. The fixture
  now supplies one whole-second instant to the session, its experience, the
  additional draft and the record. Full record equality remains required.
  No production persistence change is made; rerun is PENDING.
- The tour reached every real tab stop and the first-sip composer. Its final
  assertion expected the standalone visible title, although the current first-
  sip guide exposes a combined utterance. Actual hierarchy
  `7B44DF9F-42B3-4D9C-9AB5-DE080AEEC688.txt` contains
  `mugshot.firstSipGuide.setup` and **Mugsy says: Start with the scene. Choose the
  scene, add the photos you love, then pick the cafe.** The test now asserts that
  exact utterance within the stable guide and the real drink-name field; product
  copy remains unchanged. The final tour rerun is PENDING.
- Elsewhere action delivery is a separate parent-owned test repair.
- Cafe Session was interrupted after approximately 559 seconds. XCTest reported
  repeated 60-second **App animations complete notification not received**
  waits, then continued to deliver actions and reach Setup, Sip and Cafe. Its
  cancellation is not a behavior PASS and is not a demonstrated product hang.

The read-only motion trace found finite action/settle and bounded tap reactions
in `MugsyAnimatedView`; its model renderer has no timeline. Current Cafe surfaces
have finite step/score transitions. The V3 periodic preparation timer belongs to
Home. The 24 fps celebration loop belongs to preview/studio hosts, and the
legacy continuously animated Passport component has no current call site.
No visible unbounded animation or measured CPU/render stall was established on
the recorded Cafe path, so this lane proposes no production motion change.

The parent will rerun Cafe Session state/recovery with the existing Reduce
Motion fixture flag. That can establish behavior; it does not establish normal-
motion performance or physical-device acceptance. Retain this interrupted
normal-motion observation as an automation/quiescence limitation until separately
measured. The two framework accessibility audits were still pending at the point
of interruption and must not inherit a pass from another case.
