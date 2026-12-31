---
document_type: living
status: current
last_verified: 2026-12-31
---

# TestFlight Upload Handoff

Use this format for every Mugshot TestFlight archive, upload, or testing-group
handoff.

## TestFlight restoration — 2026-12-31

Before the restoration, App Store Connect showed 0.5.3 (8) as the highest
build and marked it **Expired**. Both original tester groups remained in place.

The owner approved 0.5.3 (9) after local checks. It uses the original build 8 commit
`e07cb5f90e5cdf3313893f2947dc31a0135fd6b9`. The only version override is
`CURRENT_PROJECT_VERSION=9` on the Xcode command line for all targets.
This keeps the original app, widget and share extension source separate
from later changes on `main` and in development builds.

The iOS 27.0 iPhone 16 Pro Simulator passed 92 tests with no skips or
failures, including the Home placeholder, Map legend, captions, location
lifecycle, upload recovery, account isolation and sharing. All eight package
revisions matched build 8. Eight disposable database suites passed. A
read-only catalog check found all 167 directly named database functions.
The list screens use the authorized v2 removal function. The legacy helper
has no callers or signed-in grant. These checks do not establish signed-in
production behavior.

An [interrupted multi-photo upload](audits/UPLOAD_PUBLICATION_INCIDENT_2026-10-23.md)
can stall on this version. The October recovery fix and newer development
features are outside this release.

The signed Release build passed local verification. The app, widget and
share extension each report 0.5.3 (9). Their provisioning profiles and
entitlements match the archived build 8. Only the build number differs in
their property lists. All eight app configuration fields match. Xcode
generated new executable identifiers and timestamps. The asset catalog
entries and App Intents actions matched after accounting for timestamps.

A temporary development signature and separate app identifier let the
same compiled Release executable launch on the connected iPhone. Its
process was still running six seconds later. The test copy omitted shared
storage, live credentials, link handling and extensions. Removing it left
the existing public and development installations in place. This checks
launch only. The in-place update, signed-in service behavior, extensions
and hands-on TestFlight acceptance remain unverified.

## Build 9 distribution

Xcode 26.2 archived 0.5.3 (9) and exported the App Store Connect package.
The archive and exported app passed signature, entitlement, provisioning
profile and debug symbol checks for all three targets. The resource files
match build 8 after normalizing timestamps. The export permits external
testing and keeps the build number fixed at 9.

The owner authorized Mugshot Team and Alpha Friends after local checks.
Xcode uploaded 0.5.3 (9) on December 31 at 5:12 PM EST. The receipt
recorded no errors. Apple issued warning 90725 about the iOS 27 SDK
requirement for uploads beginning in April 2027. This upload used the
same iOS 26.2 SDK as build 8.

Apple finished processing the upload. The testing notes are published.
Both group pages showed `Testing` and `Expires in 90 days` for
[0.5.3 (9)](https://appstoreconnect.apple.com/apps/6800003014/testflight/ios/3333f5e1-2bce-46d2-893c-b03f19ed2777).
Mugshot Team has one internal tester and receives Xcode builds automatically.
Alpha Friends has 14 external testers. Automatic tester notifications were
enabled on submission. These counts describe enrollment. Actual installs
and notification delivery remain unverified.

## What to Test — 0.5.3 (9), published

> Mugshot 0.5.3 (9) brings back the same screens and features as build 8.
> Update in TestFlight without deleting Mugshot. Open an older Journal entry,
> check its photos and confirm your cafes are still in Saved.
>
> Log a cafe sip with several photos. If an upload is interrupted, reopen
> Mugshot and check for a missing photo or duplicate sip. Confirm the post
> reaches only the audience you chose. Private sips, their photos and
> private notes should stay visible only to you.
>
> Add → Log a Sip → Home still shows “Home is under construction.” Check that
> you can return to cafe logging and open existing Home entries in Journal.

## Build 8 distribution history — 2026-09-16

The original source at `e07cb5f` passed focused iOS 27 Simulator journeys,
a signed build, installation and launch on the connected iPhone, a Release
archive and a local App Store Connect export.
Xcode Organizer uploaded the archive on 2026-09-16 at 4:32 PM EDT. App Store
Connect completed processing and recorded a 90-day testing window for
Mugshot Team and Alpha Friends. The battery-focused testing notes were
published with automatic tester notifications enabled. No App Store release
was submitted.

Build 8 packages both battery fixes, regular-weight captions, the **Your
ratings** Map legend, and the temporary central Add > Log a Sip > Home
under-construction placeholder. It does not change Supabase schema, environment,
or production data.

**Battery release hold:** Build 7 contains the confirmed continuous-location
lifecycle defect documented in the
[battery and thermal audit](audits/BATTERY_THERMAL_RUNTIME_AUDIT_2026-09-16.md).
Current source contains a locally verified remediation. The fixed development
candidate passed its first owner-observed charging and Map-to-lock battery arm:
it rose from 37% to 53% during ten plugged-in minutes with Mugshot open, then
remained at 53% during a 30-minute unplugged interval with two minutes on Map
followed by lock. This single arm has no matched control, uses coarse displayed
battery percentages, and did not include a temperature report.
Short physical Power Profiler and Logging captures verified the location-lifecycle
instrumentation and caught a source-only Home synchronization loop introduced
after build 7. That loop is fixed: settled sampled CPU fell from about 8.9% of one
core to about 0.02%, continuing post-launch network traffic stopped, and only one
Home synchronization ran. The privacy-safe instrumented Debug candidate was
installed on the connected iPhone at that time. It did not change Release analytics or
backend contracts. Matched force-quit, movement/reminder, media/upload, thermal,
and extended-discharge acceptance remain open. After the owner-observed charging
and Map-to-lock arm passed, the owner explicitly requested build 8 as the urgent
replacement TestFlight patch. Those remaining experiments stay documented as
follow-up evidence rather than a block on this owner-authorized beta replacement.

Build 8 also contains the merged product, moderation, sharing,
regression-repair, reaction, and explicit-profile-identity work. Test results
and unresolved acceptance items remain tracked in the
[feedback ledger](TESTFLIGHT_FEEDBACK_LEDGER.md).

## Build status at the September upload

- Version/build: 0.5.3 (8)
- App Store Connect status: Testing; upload and processing complete
- Testing groups: Mugshot Team and Alpha Friends assigned
- Tester notification: Automatically notify testers enabled
- Build record: `db5a2bb5-697c-40e6-9617-d8ba48825167`

## What to Test — build 0.5.3 (8), published

> Battery and heat patch: leave Mugshot open while charging, then use Map and
> lock the phone for 30 minutes. Confirm charging progresses, battery remains
> stable while locked, and the phone does not become hot. Feed and detail
> captions should use regular weight, and the personal Map legend should say
> “Your ratings.” Add > Log a Sip > Home should show the temporary “Home is
> under construction” message and return to cafe logging. Confirm ordinary cafe
> logging and publishing still work. Existing Home/Recipes content in Journal
> must remain available and unchanged.

## Historical build-7 What to Test — published

> Welcome to Mugshot

## Historical example: Build 0.5.2 (3)

- App Store Connect status: Ready to Submit
- Internal testing: Mugshot Team
- External testing: Alpha Friends and Marketing Site not yet assigned

### What to Test — ready to paste

> Please focus on sharing a Mugshot through Messages. Share a Friends or
> Everyone post and confirm the message includes a tappable Mugshot link. With
> Mugshot installed, the link should open the real post in the iOS app. Without
> the app, it should open the same post on the web without requiring sign-in,
> with clear options to browse Mugshot or join TestFlight. Confirm the shared
> post's photos, author, drink, cafe, caption, rating, and tasting details are
> accurate. Private posts must remain unshareable by public link. Also check
> that Feed, Journal, Map, Saved, profile, photo loading, and existing post
> details still work normally. Please report broken or missing images, links
> that open the wrong post, unexpected sign-in prompts, exposed private
> information, or links that fail to open after relaunching the app.

## Notification candidate template

Use only after the exact candidate has passed Simulator and connected-iPhone
gates and the user has explicitly requested upload:

Source 0.5.3 (5) contains the v3 notification lifecycle but is not yet eligible
for upload. Deterministic verification and the Simulator runtime gate passed.
Signed build/install/launch, permission, active sandbox v3 registration,
preference-off removal/re-registration, terminated cold launch, one real
background sandbox send, unread Activity presentation, mark-one-read authority,
and in-app routing passed. That pass exposed a Feed bell that stayed stale until
activation. Its direct shared-store observation fix passed full-static 12/0/1
and a second signed-device delivery/read reproduction: the authoritative count,
Activity marker, and Feed bell cleared immediately without relaunch. Foreground
alert, visually observed background alert/app-icon badge, notification-tapped
cold launch, category suppression, sign-out, and the remaining device matrix
still remain.
Do not infer candidate readiness from the production worker being configured.

> Please focus on Mugshot Activity and iOS notifications. From a second test
> account, create normal friend-post, tag, like, comment/mention,
> friend-request, and collaborative-list activity. Confirm the recipient sees the correct in-app
> Activity item and, when its category is enabled, a notification. Test with the
> app open, in the background, and fully closed; tapping must open the intended
> Mugshot content for the signed-in recipient. Read one item and then all items
> and confirm both the Activity indicator and app-icon badge converge. Turning
> push or a category off must stop new push for that choice without removing
> in-app Activity. Signing out, switching accounts, blocking someone, or opening
> removed/private content must never expose another account's activity or
> content. Also confirm nearby cafe reminders still route correctly. Report
> missing or duplicate alerts, stale badges, wrong destinations, noisy friend-
> post volume, or any privacy or account mismatch immediately.
