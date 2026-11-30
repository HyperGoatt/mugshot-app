---
document_type: historical
status: locally_verified
audit_date: 2026-11-30
---

# Neutral Like glyph — ECC RED/fix/GREEN evidence

A newly observed TestFlight complaint described a heart changing into a
thumb after reaction. Source tracing confirms the same presentation mismatch
on the current-main baseline: the neutral control is labeled Like but renders
a heart; a normal tap chooses the canonical `like` kind and immediately
renders its filled thumb. The optimistic state produces the transition before
a network response. This does not establish that the stored reaction kind or
counts were incorrect.

## Regression and valid RED

The tests-only checkpoint is **`8e542e1`**
(`test: reproduce neutral Like reaction glyph mismatch`). Its only committed
file is `testMugshotTests/SipDetailPresentationTests.swift`.

The audit coordinator executed the combined native regression batch and
recorded **43 executed, 42 passed, one failed** in the ignored local bundle
`.codex/testflight-readiness-2026-11-30/combined-regression-red.xcresult`.
The failing case is
`SipDetailPresentationTests.neutralLikeControlUsesThumbAndPreservesExplicitReactionGlyphs()`:
`SipDetailAction.like.systemImage` returned `heart` while the expected neutral
Like glyph was `hand.thumbsup` at test line 49. This is an assertion RED for
the reported behavior, not a compiler/tooling failure. The bundle was captured
from the working candidate before the scoped checkpoint; the checkpoint is not
a claim that every concurrent candidate change was committed at that instant.

## Minimal presentation fix

`PostReactionKind.controlSystemImage(for:)` is the shared native presentation
policy. A missing selection uses the unfilled thumb; selected Like uses its
existing filled thumb. Explicit Love, Laugh and Yummy retain their existing
heart, smile and cup glyphs. Feed, the detail action and active detail dock use
the same policy. Existing local/legacy Like controls also call it, preventing a
different neutral glyph on those routes.

The kind wire values, mutation/ownership/rollback behavior, reaction counts,
people-list kind mapping, and coffee reaction-total icon are unchanged. No
backend contract, migration, notification rollout, marketing version or
distribution action is required by this glyph fix.

The regression now additionally asserts shared-policy output for no selection
and all four selected kinds. This extends presentation coverage while retaining
the existing add/change/remove selection/count test.

## Native GREEN and remaining acceptance

The parent coordinator reports that the native unit-coverage batch passes all
reaction cases, including the new neutral/shared-policy assertions. The result
is retained in the ignored local bundle
`.codex/testflight-readiness-2026-11-30/native-unit-coverage.xcresult`.
This establishes the scoped reaction regression GREEN after the valid RED.

The containing batch reports **618 passed, five failed and one intentional
hosted skip**. It is not an overall green batch. The five unrelated fixture
failures remain in the parent's audit and are being repaired separately; they
are not removed from this record or relabeled as reaction passes. The parent
owns exact result-node review and the subsequent broader verification report.

Scoped diff/whitespace review passes. The parent coordinator owns the
consolidated UI and signed-device acceptance; those results remain pending.
No separate Xcode invocation, production write or TestFlight action was
performed in this lane. Do not mark the report TestFlight-accepted from source
or local testing alone.

The newly observed keyboard-dismissal complaint remains a separate runtime
acceptance item. Current composer source already has keyboard-toolbar Done,
resigns first responder, and supports interactive scroll dismissal; that Done
implementation predates the historical report. This change does not claim to
fix it.
