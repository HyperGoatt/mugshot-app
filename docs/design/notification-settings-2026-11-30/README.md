# Two notification choices — native review, November 30

Historical native evidence for the [current settings contract](../../MUGSY_REMINDERS.md#current-settings-contract--november-30).
Seven unaltered iOS 27 Simulator PNGs are promoted here: six from passing test
cases and one settled manual runtime capture. An eighth source attachment,
capture 11, is retained as superseded historical evidence and is not displayed.
They show **Reminders** and **Friend activity** inline in existing Settings,
independent choices, failed-save recovery, accessibility text and Journal
placement. The settled runtime and pixels confirm Friend activity on while
Reminders remains off.

[Open the gallery](index.html). [captures.json](captures.json) records the original
attachment name, test identifier, passing result and result bundle for XCTest
images. It separately records the MCP/simctl method, final source commit and
confirmed runtime values for capture 14, plus time and SHA-256 for every image. The screenshots are copied byte for byte; there is no
cropping, compositing, annotation or image generation.

Captures 10–12 come from `/tmp/mugsy-two-toggles-v3.xcresult`. Capture 13 and the
Feed/Journal context captures 07–09 come from passing cases in
`/tmp/mugsy-two-toggles-v2.xcresult`. The earlier bundle also contains failed
attempts for the normal/retry journeys; those failed-case attachments are not
promoted here. The v3 normal/retry journeys passed after the test tapped the
trailing native switch instead of the accessibility row label.

Capture 11 visibly shows Reminders on and Friend activity off. Its same passing
test ends by asserting the opposite independent combination through accessibility.
The PNG is preserved as captured and marked `held_superseded_by_settled_capture_14` in
the manifest; it is not displayed in the gallery or treated as confirmed visual
proof of the final state. Settled capture 14 supersedes it.

Capture 14 was taken from final source `d0388be` through a fresh Simulator
runtime session. MCP launched the safe settings fixture, tapped the actual
Friend activity switch and obtained a fresh accessibility snapshot reporting
Reminders `0` and Friend activity `1`. The raw `simctl` screenshot was visually
inspected and copied unchanged. This is direct runtime evidence, not an XCTest
attachment or an additional passing test.

The settings use the production SwiftUI views with a fictional account and an
injected notification-group service. The Feed/Journal journey uses the production
MainTab shell with fictional local data. No real account, backend mutation,
notification enrollment, permission prompt, provider delivery or analytics is
used. These captures establish native presentation and the named test behavior;
production RPC deployment, physical notification receipt, owner acceptance and
TestFlight remain separate evidence.

This review supersedes the earlier advanced-settings presentation for current
UI review. The nine [November 25 captures](../mugsy-reminders-2026-11-25/index.html)
and their hashes remain unchanged as dated history. The source base recorded in
the manifest identifies the working tree's starting commit for the earlier
result bundles. Capture 14 separately records its final committed source.
