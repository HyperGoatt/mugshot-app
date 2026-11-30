# Compact Mugsy reminder themes — November 30

> Current layout: [centered Activity and rich push review](../mugsy-rich-push-2026-11-30/README.md)
> supersedes the top-aligned artwork shown here. Original captures remain unchanged.

![Native Activity preview](compact-reminder-themes.png)

This unaltered native iOS 27 Simulator capture shows approved Celebration,
Journal and Heart looks beside a fictional friend's 44-point avatar. Mugsy
occupies the same 44-point image slot, with alpha-derived registration preserving
the complete artwork. Title and body share the existing social-row alignment;
the visible author subline is removed. Runtime accessibility labels still identify
Mugsy, with decorative artwork hidden from VoiceOver.

The [current notification contract](../../NOTIFICATION_SYSTEM.md#activity-inbox-amendment--2026-11-30)
records all nine reminder-family mappings and the safe fallback. No PNG,
identity geometry or palette was edited. Default catalog framing elsewhere
remains 84%; Activity alone fills the avatar bounds.

Source `a90354f` passed a Debug Simulator compile, all ten fast static checks and
independent SwiftUI/brand review. The source-matched app was launched with the
existing isolated Activity fixture. This is a focused presentation review, not
a new XCTest run or production-content capture. The fixture authenticates no
real account, uses no backend data, changes no notification preference and emits
no production analytics. [capture.json](capture.json) records the raw PNG hash,
resolution, source, launch arguments, Simulator and capture method. The optimized
MCP screenshot was used for initial inspection; this artifact is the separate
full-resolution original Simulator PNG.

The [earlier Activity review](../activity-inbox-2026-11-30/README.md) retains the
original presentation and behavior-test evidence. Backend deployment, hardware
installation/launch, visual owner acceptance and TestFlight are separate states.

Signed development **0.5.3 (25)** from native source `a90354f` also compiled,
installed in place and launched on the owner's connected iPhone with the Activity
entry argument. A separate installed-app query confirms the version/build;
before/after read-only copies preserve all 52 app-support files byte for byte.
No uninstall/reset or production notification send occurred. This installation
record is distinct from the fictional screenshot, visual owner acceptance and
real push receipt. No TestFlight archive or upload occurred.
