---
document_type: historical
status: in-progress
---

# Performance and accessibility evidence

This record applies the SwiftUI Performance Audit and ECC Accessibility lenses
to the current-main candidate. Source review, automated interaction and physical
measurement establish different things. Historical build-8 battery observations
are preserved in their dated reports and are not acceptance of build 28.

The framework audits reproduced two accessibility-structure failures: a tiny
decorative Map legend node and Home's Save as recipe label retaining its small
hit area despite an outer 44-point frame. The correction groups each legend
entry as static text and moves minimum hit areas inside the three related Home
button labels. Visible copy, thresholds and actions are preserved. Focused GREEN
is pending; [the exact RED evidence](ACCESSIBILITY_TDD.md) is retained.

## Source and state review

| Boundary | Observed source behavior | Limit of evidence |
| --- | --- | --- |
| Location ownership | `LocationManager` starts continuous updates idempotently; the visible Map owns them. Stop/deinit clear ownership; denied authorization stops updates. Existing permission requests use a one-shot fix. | Device Map-to-background/lock measurement is still required. |
| Recovery lifetime | Visit publication has a finite background lease with cancellation on expiration. Account changes cancel recovery; foreground/network changes control eligibility. Home work cancels when inactive. | No promise of completion after OS termination or exhausted background time. |
| Protected images | Account/generation checks fence async results. In-flight requests coalesce; pixels are memory-only with 64 MiB / 80-image limits, and authorization bookkeeping is bounded. | Limits are implementation policy, not measured peak process memory. Photo-heavy hardware navigation still needs profiling. |
| Place imports | The audit's new owner-activation fence rejects stale callbacks and preserves durable retries; 13 native cases pass. | Queue/transport tests do not measure actual share-extension UI or hardware latency. |
| Developer entry points | Root fixture/Studio entry points and reminder Studio are guarded by `#if DEBUG`; ordinary Release packaging must independently confirm these strings/routes are absent. | A Debug fixture launch does not establish normal Release behavior. |
| Keyboard and interaction | The consolidated runtime manifest includes plain-text search, drink-name typing, repeated Return input, navigation and reachable composer controls. | A stale selector failure must be repaired and rerun; screenshots alone do not prove typing responsiveness. |

The audit does not broaden this into an architecture refactor. A source pattern
or unmeasured suspicion is not labeled a performance defect.

## Runtime matrix

The [runtime matrix](RUNTIME_MATRIX.md) and [selector manifest](RUNTIME_SELECTORS.json)
map normal and failure states. Record actual results, source identity and result
bundles there. Supplemental checks cover compact screens, iPad, accessibility
XXXL and Reduce Motion. Framework accessibility audits are useful for labels,
contrast and reachable controls, but cannot substitute for listening to VoiceOver.

## Required physical evidence

The connected iPhone reports development build 27. Initial backup attempts failed
because its CoreDevice connection dropped. The connection subsequently recovered.
A broad Library copy stopped at Apple's protected SplashBoard snapshot; narrower
durable copies succeeded: all 52 app-support files, the app preferences file and
the app-group preferences file are backed up with SHA-256 hashes. Documents is
absent. Root app-group access is restricted by CoreDevice; its permitted Library
copy succeeded. The place-import queue uses that backed-up app-group UserDefaults
suite. No replacement installation has occurred yet.

All five compact-phone cases passed on iPhone SE 3 / iOS 27, including Saved
accessibility XXXL, reachable reminder toggles, Weekly Pour largest text/Reduce
Motion, reduced-motion refresh and composer cafe selection. This establishes
those fixture interactions, not spoken VoiceOver or hardware battery behavior.

After the safety backup and in-place candidate installation:

1. Exercise search and composer typing, keyboard Done/Return/dismissal, back and
   tab navigation. Record visible stalls and any lost input.
2. Navigate photo-heavy Feed, detail and Journal repeatedly. Capture a bounded
   Instruments profile if memory/animation symptoms appear; report actual
   allocations, retained images, hitches and recovery behavior when measured.
3. Enter Map, leave the tab, background and lock. Verify continuous location
   stops, settled network/recovery work does not loop, and the app resumes
   correctly. Use a named physical capture and separate plugged/unplugged battery
   observations; simulator CPU cannot establish battery discharge.
4. Listen to VoiceOver across onboarding, composer, Saved, Activity, toggles and
   recovery. Verify focus order, selected states, actionable labels and that
   controls remain reachable at largest text with Reduce Motion.
5. Check camera/Photos permissions, native share/widget/universal-link handoffs
   and denied/unavailable states. Production APNs and the actual build-8 upgrade
   remain processed-TestFlight gates.

Until these essential candidate-specific observations are recorded, this record
does not claim physical performance, spoken accessibility or release acceptance.
