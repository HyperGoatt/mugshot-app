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
