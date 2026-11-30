# Centered Mugsy and rich push review — November 30

![Native centered Activity](centered-activity.png)

The original Simulator PNG shows the production Activity row with approved
Celebration, Journal and Heart poses beside a fictional friend. Artwork and
unread indicators are vertically centered against the complete message height,
including wrapping. The 44-point slots, shared text alignment and compact copy
remain. Source `a810fb7` owns the native code in this capture and phone build 26.
[capture.json](capture.json) records resolution, SHA-256, source and safe fixture.
No crop, composite, generated UI or image edit is applied.

Activity, the native copy validator and the notification extension now share
one family-to-asset map. The extension bundles eleven approved original PNGs,
retains legacy in-flight artwork, and uses an alpha-safe thumbnail square.
The [current notification contract](../../NOTIFICATION_SYSTEM.md#rich-mugsy-pushes-and-owner-preview--2026-11-30)
records version compatibility and quiet fallback. Apple still owns the native
notification layout and expanded media presentation; the app icon is unchanged.

Focused native checks pass nine XCTest methods and 22 Swift Testing cases in
`/tmp/mugshot-rich-push-native-v1.xcresult`, including actual embedded PNG inventory,
all reviewed family variants, invalid/expired/mixed envelopes, thumbnail bounds,
owner routing and quiet foreground handling. The standalone creative runner passes
76 assertions. This fixture does not authenticate an account, use production
content, send a notification or emit production analytics.

Signed development **0.5.3 (26)** is installed and launched in place on the owner's
iPhone. All 52 pre-install app-support files remain: 51 byte-identical and one
semantically equal JSON rewrite after normalizing unordered completed-ingredient
IDs. Actual iOS permission and centered Activity were inspected through Mirroring.

The explicitly requested one-shot internal preview reached APNs with HTTP 200 and
`providerAccepted: true`; its fenced receipt, diagnostic opportunity, real
attention charge and genuine Activity entry are accepted. The operator left the
preview unopened for the owner. It targets one verified sandbox installation and
approved second-memory Celebration message. Global shadow timing and ongoing
preferences are preserved; no other account was sent a test. The backend resolver
retains its owned composer destination.

After Mirroring was closed to hand the phone back, the owner confirmed that the
notification arrived, looked good and tapping it opened Log a Sip. This establishes
real phone appearance/tap acceptance for this logging invitation, with no claim
for every collapsed/expanded/hidden-preview state. The direct composer is the
intended logging destination; Weekly Pour and anniversaries keep their exact
recap/memory routes. No notification or security setting was changed to recover
phone access.

Backend proof: 94 disposable SQL assertions, 31 real PostgreSQL concurrency checks
and 35 focused Deno tests passed, including nonce replay, pause, privacy, budgets,
provider ambiguity, token rotation and conditional invalid-token cleanup. The
full backend/static command passes 14 checks with the optional SQL parser skipped;
SQL behavior is exercised by the disposable and real-connection contracts. There
is no TestFlight archive/upload or automatic promotion of engagement sending.

The [earlier compact-theme capture](../activity-mugsy-themes-2026-11-30/README.md)
remains historical evidence before this vertical-centering adjustment.
