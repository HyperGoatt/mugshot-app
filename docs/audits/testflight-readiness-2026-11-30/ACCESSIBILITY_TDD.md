---
document_type: historical
status: in-progress
---

# Map legend and Home button accessibility — ECC evidence

The iOS 27 framework audit at source `e2414bc` reported a 10 by 10 point,
unlabeled `Other` element at `(73.33, 730.33)` in the Map rating legend.
The retained screenshot locates it at the High rating dot. The source already
marks the decorative Circle hidden; this result does not prove that VoiceOver
speaks the dot. It does establish a failing framework accessibility check that
needs a coherent semantic representation and a rerun.

## RED

- Selector: `testMugshotUITests/testMugshotUITests/testPolishedTabSurfacesPassAccessibilityAudit`.
- Result: **FAIL**, `Hit area is too small`; no issue was ignored for the legend.
- Bundle: `.codex/testflight-readiness-2026-11-30/deterministic-acceptance.xcresult`.
- Diagnostic: `deterministic-acceptance-attachments/D3CB6F2A-CB90-4AFB-8C5D-57D772FBC918.txt`.
- Screenshot: `deterministic-acceptance-attachments/5E0D6369-E21E-4331-A398-434A1648EE4C.png`.
- The existing narrow exception for Apple's Map Legal link remains separate.

The same batch passed all 11 native methods in the two recovery suites, including
23 boundary examples, and passed onboarding and the resumed cafe-session journey.
It failed three UI methods overall. The other two failures were test drivers:
the Home Quick log is a pinned footer sibling below the primary button, and the
Elsewhere run had a hardware keyboard without an onscreen keyboard to dismiss.
Commit `6934537` corrects those assumptions without removing their save, privacy,
relaunch or framework-audit assertions.

## Intended correction and acceptance boundary

Expose each legend entry as one static element with its existing descriptive
label and value. Keep its visual appearance and the three rating thresholds
unchanged. Rerun the failed framework audit, then retain separate spoken
VoiceOver acceptance on the physical candidate. A passing automated audit alone
cannot establish spoken focus order or listening quality.

The next focused run at `6934537` reached and passed the Home setup and
reflection framework audits, then failed the saved surface at Save as recipe.
Its visual Label remained a small hit area because the 44-point frame was
outside the Button label. The related setup-update and History buttons share
that construction. Move the frame and content shape into each label while
preserving their actions. The retained RED bundle is
`.codex/testflight-readiness-2026-11-30/remaining-journeys.xcresult`, with element
screenshot `remaining-journeys-attachments/9E927715-E861-4491-9962-7B3865A37414.png`.

The Elsewhere hierarchy additionally proves that iOS inherited a card identifier
over all Audience and Raw note children. Remove the unused card-wide identifier
to retain the existing individual control identifiers. The test now enters the
required authored caption and reveals the audience before asserting its initial
Private choice; no audience/default or caption-validation behavior changes.

GREEN remains pending.

## Subsequent framework findings

At `727a3ec`, Home's earlier hit-area issue and Map's legend issue no longer
failed. The saved Home surface then failed `.textClipped` on its `4 of 4`
toolbar progress. That saved-attempt toolbar branch lacked the intrinsic-size
modifier present in the ordinary composer branch. Add intrinsic sizing and
modest padding to that exact saved branch without changing its spoken label.

The Map/Feed audit reached Feed and found its small decorative sparkles Image
exposed as an accessibility element. Hide that decoration. Its neighboring
dismiss label was 28 points; place eight points of padding inside that label.
The shared circular icon component also retained 36/38-point actionable labels;
give that component a minimum 44-point label frame/content shape around the
existing visual circle. Source review confirms these controls are actions.
Recheck compact layouts because the shared minimum affects their layout.

Retained bundle: `.codex/testflight-readiness-2026-11-30/accessibility-edges.xcresult`.
Home element screenshot: `accessibility-edges-attachments/5FFA2411-9F46-4D6B-B982-0D3F0C2BD936.png`.
Feed element screenshot: `accessibility-edges-attachments/9972A13B-A690-415D-A7B4-A91706FAA157.png`.

The two isolated framework-audit methods now continue after recorded failures
so one diagnostic pass can retain every reported issue and reach subsequent
surfaces. Every unignored issue still fails the test; no audit category or
product finding is suppressed. Ordinary journey tests still stop on failure.

## Journal summary clipping

The `ff2efaa` focused run passed all six build-8 compatibility methods (12
examples), Map Recent, Elsewhere private save/relaunch, and all three Home
framework-audit surfaces. Map, Feed and Saved also passed. Journal reported two
text-clipping issues, including its profile summary at `(88, 173.67, 235.67, 13.33)`.
The element screenshot visibly ends `taste still for…` at default text size.
The source forced all three summary facts onto one line inside the profile row.

Remove that single-line constraint and allow vertical intrinsic sizing with
leading multiline alignment. The row has no fixed height, so it can grow around
the unchanged avatar, chevron, counts and profile-opening action. Preserve the
full summary copy and the framework's `.textClipped` category.

Retained bundle: `.codex/testflight-readiness-2026-11-30/focused-final.xcresult`.
Diagnostic: `focused-final-attachments/87EF6D6C-5776-4D05-949E-447DC24F166A.txt`.
Element screenshot: `focused-final-attachments/00BF607B-EA88-41C1-A488-0E592CA74CA5.png`.
The run is **9 passing methods / 1 failing method**, with seven argument runs
in its one parameterized method; it is not an overall GREEN bundle.

## Compact Feed header

The additional compact consumer run at `0c1c71` completed six passes and two
failed methods. Its framework sweep found Feed's scope explanation constrained
to 74 by 27 points beside the header actions. The element screenshot visibly
truncates `Friends, flavors, and…`. The header's fixed two-line height and narrow
side-by-side subtitle do not accommodate its complete wording on this screen.

Place the unchanged explanation below the title/action row with the same body
font, color and spacing primitives, full available width and intrinsic height.
Keep the original title, controls, callbacks and scope behavior. This also
preserves the newly expanded hit areas. Additional anonymous Map/Journal
framework findings remain under diagnosis; they are not automatically
attributed to this source defect.

Retained bundle: `.codex/testflight-readiness-2026-11-30/compact-final.xcresult`.
Feed diagnostic: `compact-final-attachments/A07D928D-0084-47A7-A0B9-698D10C3B724.txt`.
Element screenshot: `compact-final-attachments/9F5BA151-AEBC-4C43-B919-51E1D925A185.png`.
