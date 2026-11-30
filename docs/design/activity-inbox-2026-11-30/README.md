# Activity inbox — native review, November 30

> Presentation update: the [compact themed Mugsy rows](../activity-mugsy-themes-2026-11-30/README.md)
> supersede the original avatar sizing and visible author subline below. These
> original captures and behavior-test results remain historical evidence.

Five unaltered iOS 27 Simulator screenshots show the production Activity screen
with Mugsy reminders beside friend activity, unavailable-reminder recovery, and
the Feed refresh component during loading and after completion.
[Open the gallery](index.html).

The review reuses the approved Mugsy Journal pose, existing cream and mint
surfaces, and native typography. Each reminder identifies Mugsy, keeps the
message readable, and uses the same timeline as social activity. The two
notification switches in Settings remain the existing controls.

The selected captures come from passing cases in
`/tmp/mugshot-activity-inbox-v3.xcresult`. The mixed-inbox journey also verifies
that Read all clears unread state without opening a reminder. The unavailable
journey verifies an explanation and a working Open Journal action. A separate
passing case in that bundle verifies that Weekly Pour preserves its originally
promised week. The screenshots alone do not establish those later assertions;
their named test cases provide that behavior evidence.

Captures 03–05 come from passing cases in
`/tmp/mugshot-activity-inbox-v5.xcresult`. Capture 03 shows the loading region
below the Feed controls. Capture 04 shows that region removed after the fixture
completes, with the Feed title, subtitle, scope controls and first card visible
in the normal resting layout. A still image does not establish whether the
header stays fixed throughout a continuous gesture. Capture 05 shows the
loading state with the fixture's Reduce Motion override; its passing journey
then verifies completion and removal. A still image cannot demonstrate motion.

Verification is scoped precisely: **80 native contract tests passed in v3**,
**six refresh state tests passed in v4**, and **all six distinct UI journeys
passed across v3 and v5**. The v3 and v4 bundles each contain two failed refresh
accessibility cases; neither entire bundle is reported as green. The v5 UI
rerun passed after the inactive refresh overlay was conditionally removed.
No image from a failed case is promoted here. [captures.json](captures.json)
records the exact attachment, selected case result, source bundle, Simulator,
timestamp and SHA-256 for each PNG. Images are copied byte for byte; there is no
cropping, annotation, compositing or generated UI.

The Activity fixture uses production SwiftUI rows, the bell and the account
store with an injected service and fictional activity. The refresh fixture uses
the production refresh component and Feed cards with static local sample data,
a controlled delay and an on-screen fixture completion counter. Neither fixture
authenticates a real account, sends a notification, changes backend data, enrolls
anyone in reminders or emits production analytics. Listing or reading a reminder
remains separate from opening its authorized destination. These images establish native
presentation and the named Simulator checks; production deployment, real
delivery, physical-device acceptance and TestFlight remain separate gates.

The captured source was an uncommitted feature worktree based on the commit in
the manifest. That base alone does not identify the complete implementation;
the result bundle is the capture authority. Existing dated galleries remain
unchanged, including the [two-choice Settings review](../notification-settings-2026-11-30/index.html).
