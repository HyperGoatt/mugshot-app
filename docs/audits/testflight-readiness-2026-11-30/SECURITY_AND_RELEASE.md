---
document_type: historical
status: snapshot
date: 2026-11-30
---

# Security and release boundary review

This review targets the current-main candidate starting at `ad321bb5694da39660e6a88b5e324552637bc45d` in `codex/testflight-readiness-audit`. It applies ECC security review, click-path tracing and verification principles. Held Home V4, Pocket Sip, optional-assistant and premium-polish branches are excluded. Source review, local checks, hosted configuration, physical acceptance and TestFlight acceptance remain separate evidence.

## Findings and disposition

| ID | Severity | Finding | Disposition |
| --- | --- | --- | --- |
| SEC-001 | P1 privacy | Opening an owned Nearby reminder passed the remote cafe UUID into the discovery analytics event, contrary to the living analytics identifier exclusion. | **LOCALLY FIXED:** valid native RED followed by **12/12 analytics GREEN**, with identifier serialization removed at the shared event boundary. |
| SEC-002 | P2 maintenance | The lockfile pins swift-crypto 4.5.0, which matches three advisories affecting its separate CryptoExtras product. Source graph review finds no CryptoExtras dependency or affected API call in this iOS candidate. | **No identified reachable iOS path.** Preserve the reachability record and review a compatible dependency update separately; binary/product-graph confirmation remains pending with Release inspection. |
| REL-001 | Release gate | Checked-in app and extension versions remain 0.5.3 (8); the recorded development installation is 0.5.3 (27) under the separate development bundle identity. | **PENDING:** choose an unused App Store Connect build number, retain marketing version 0.5.3, and verify one number across all targets. |
| REL-002 | Release gate | The notification-service extension has a configured App Store provisioning profile, but source configuration alone proves neither profile availability nor signed Release packaging. | **PENDING:** parent-owned Release compile/profile and packaged-entitlement checks. No archive, export or upload is authorized by this review. |

### SEC-001 trace and regression

Before the fix, `MainTabView.handlePendingNearbyReminder` supplied `cafe.remoteCafeId` to `.discovery(.nearbyReminderOpened, ...)`, `MugshotAnalyticsEvent.payload` added the UUID as `cafe_id`, and `MugshotAnalytics.capture` forwarded the properties unchanged. This was an actual source path, not a hypothetical field. No production analytics query was performed to establish historical transmission.

The separate owner-bound `DiscoveryInteractionService.record` intentionally retains cafe/place IDs for the application contract. Its `consumeAttributionAndCapture` already passes no cafe ID to product analytics. The fix should preserve that distinction and the discovery event names, source, surface and ranking metadata.

`MugshotAnalyticsTests.discoveryTelemetryOmitsCafeIdentifiersAndPreservesStructuralAttribution` uses a transport spy and isolated deletion-quarantine path. It captures a discovery event with a real non-nil UUID and checks that neither the identifier key nor its value reaches telemetry, while preserving structural attribution and a nil-ID control. The initial native method-selector attempt executed zero cases and is not RED evidence. The parent then ran the entire analytics suite: **12 executed, 11 passed, one failed**, at the new identifier assertion. The retained bundle is `.codex/testflight-readiness-2026-11-30/analytics-red-suite.xcresult`.

Test-only RED checkpoint `779aa5e` contains only `MugshotAnalyticsTests.swift`. The minimal production fix ignores the existing compatibility argument at the discovery event builder and removes `cafe_id` serialization for every caller, preserving the event interface and owner-bound discovery storage. Scoped whitespace checks pass. The parent confirms **12/12 analytics cases pass** in `.codex/testflight-readiness-2026-11-30/combined-regression-red.xcresult`. That mixed bundle contains 43 executed cases, 42 passes and a separate intentional reaction RED; the bundle is not described as globally passing. The zero-case selector attempt remains recorded separately from valid RED and GREEN evidence.

### Hosted-contract source corrections

The first disposable hosted run retained at `.codex/testflight-readiness-2026-11-30/hosted-contracts.log` reports **63 passed, three failed**. Those initial assertions expected automatic push consent or expected inner checks in function bodies that now delegate through November's consent/attention wrappers. No production migration or application behavior was changed to satisfy them.

- `alpha_activity_delivery_contract.sql` now proves fresh preference/group reads and device registration do not grant consent, push-off users retain readable Activity with no queued push, explicit Friend activity opt-in enables its transport independently, and retried opt-in is idempotent. Original post/private-tag, moderation, blocking and invitation checks remain.
- `alpha_activity_delivery_hardening_security.sql` follows the public v3 attention wrapper to its private copy/badge delegate, retains all original lease, unread, retry and eligibility checks, and adds service-only delegation plus fail-closed attention assertions.
- `alpha_collaborative_list_activity_lifecycle_security.sql` validates both the independent group wrapper and its private per-category delegate. It retains all eight lifecycle mappings and ownership/grant checks, then behaviorally exercises Friend activity OFF, Reminders-only transport, explicit social ON, unknown-kind denial, legacy collaborative-category OFF, and preservation of Reminders when the social group turns off.

The three test changes pass `git diff --check`. Parent-owned hosted rerun remains **PENDING**; source correction alone is not a passing database contract result.

## Source boundaries inspected

| Area | Source evidence | Result and practical limit |
| --- | --- | --- |
| Authentication and sign-out | `AppAuthModel` authentication epochs, serialized mutation gate, `finishAuthentication`, `signOut`, and account reset | Async identity/profile work rechecks operation and session identity. Sign-out unregisters the device before dropping Auth, permits truthful offline local sign-out, clears account state and returns to guest scope. Source review does not accept real provider callbacks or device lifecycle. |
| Destructive actions and recovery | `AccountDeletionService`, `delete-account/index.ts`, `AccountDataLifecycleTests` | Client guards the expected subject; server verifies the bearer with Auth before destructive authorization, uses step-up and recovery capabilities, and leases durable jobs. Existing tests cover subject mismatch, acknowledgement loss, repeated recovery and partial export. No deletion was executed on a live account. |
| Safety actions | `SocialSafetyService` and `SocialSafetyStoreTests` | Report/appeal receipts remain owner-scoped, protected local details migrate out of UserDefaults, and block/unblock responses are checked against the expected owner. Existing late-response/account-switch cases should be reused. |
| Private media | `ProtectedImageStore`, `HomeRecipeMediaService`, `_shared/capability-media.ts` | Decoded protected pixels are memory-only, short authorization receipts are owner-scoped, and account changes invalidate flights and images. Home attempt paths enforce owner/UUID structure. Public-link media signing checks authorized projection, owner, visit and bucket before a short-lived signature; malformed own-Storage references fail closed. |
| Anonymous sharing | `shared-profile/index.ts`, `shared-mugshot/index.ts`, `public-cafe-list/index.ts` | Post/profile capabilities first use anonymous projections. The server-only post owner lookup is kept out of the response. Cafe-list media uses an anonymous client and Storage RLS. Templates escape user strings and responses prevent caching. These source boundaries do not establish current marketing-route deployment or permission behavior. |
| Recent SQL surfaces | Mugsy attention, notification-groups and Activity-inbox migrations | Private operational tables enable RLS and revoke direct client access. Owner facades bind `auth.uid()` and reject a mismatching expected-owner header; worker facades require service role. Definer functions set an empty search path. Existing grants/denial/concurrency contracts remain the behavioral proof. |
| Telemetry and erasure | `MugshotAnalytics`, `AnalyticsDeletionQuarantine`, app privacy manifest | Replay, interaction autocapture, screen autocapture, surveys and SDK swizzling are disabled. Sign-out resets SDK identity. Deletion stops the SDK and gates startup on local telemetry disposal. SEC-001 is the identified exception to the identifier contract. |
| Developer entry points | `testMugshotApp`, `MugshotRootView`, Settings, developer hosts | Studio, preview hosts, initial fixture seeding and developer Settings links are DEBUG-only. Some argument predicates and the Release `--ui-testing` branch remain compiled; no URL-to-argument bridge was found. No externally reachable bypass was established. Release inspection must verify normal launch and diagnostic exclusion. |
| Extension content | `MugshotNotificationService/NotificationService.swift`, attachment policy and creative tests | The extension reads reviewed local artwork, does not load private media or use a network client, falls back to original text, and completes once on success/failure/expiry. Creative tests cover malformed/mixed envelopes, exact legacy mappings and framing. Exact shipped artwork/catalog agreement remains a packaging check. |
| Battery and task ownership | `LocationManager`, Nearby coordinator, `MainTabView`, recovery coordinator, `BatteryDiagnostics` | Continuous location belongs only to the visible active Map; other location requests are one-shot. Nearby requires prior explicit permission/eligible regions. Recovery is single-flight, cancellation/lease-aware, and not recursively restarted after success. The Mugsy heartbeat is bounded to active-owner foreground state. Diagnostics compile to no-ops in Release. Hardware energy/thermal acceptance remains separate. |

The existing `PendingPlaceImportCoordinator` late-owner-response hypothesis belongs to the coordinated account/recovery audit. This report does not claim that source review alone reproduces it.

## Packaging, privacy and compatibility

- Release uses `co.mugshot.app`, production APNs, Apple Distribution and the App Store profiles. Physical Debug uses `co.mugshot.app.dev`, sandbox APNs and Apple Development. Verify compiled capability, signed entitlement, bundle ID and registration environment together; development delivery is not production APNs acceptance.
- The app, share extension and notification-service extension use consistent suffixes; the app/share group is `group.co.mugshot.app.candlewood`. Verify the signed group, pending-command ownership and real production-upgrade preservation. Do not uninstall the owner's app to simplify testing.
- The main privacy manifest declares UserDefaults reasons `CA92.1` and `1C8F.1`, no tracking, and the app's linked functionality/analytics categories. The share extension declares its app-group UserDefaults reason. The widgets manifest declares no collection. Plist syntax passes for all ten inspected Info.plist, privacy and entitlement files. Syntax is not privacy-label or archive validation.
- Preserve the declared iOS 18.5 deployment target and iPhone/iPad families. Do not treat a newer Simulator result as acceptance of every supported OS/device.
- Preserve notification registration/capability compatibility, owner-bound group/inbox RPCs, route version 1, artwork version 2, old reflection payloads, stored drafts/Home data and private-media authorization. Unknown artwork/backend capability must retain honest fallback.
- Production's accepted migration superset is not an instruction to rewrite source history or remove hosted migrations. Parent-owned inventory records the reviewed 188-source/190-hosted distinction, including the separate optional-assistance/deletion-control deployment. No backend changes were made by this lane.
- Keep both Mugsy shadow observation clocks and the empty ordinary-delivery pilot boundary unchanged. Installing a beta does not authorize engagement sending or count as physical version-two APNs receipt.

## Dependency advisory review

The eight Swift pins were read from the committed `Package.resolved`: Supabase Swift 2.54.1, PostHog iOS 3.68.4, swift-crypto 4.5.0, swift-asn1 1.7.1, swift-http-types 1.6.0, swift-clocks 1.1.0, swift-concurrency-extras 1.4.0 and xctest-dynamic-overlay 1.10.1. Public maintainer advisory pages were inspected on November 30; this is a bounded advisory/reachability review, not a claim of zero undisclosed vulnerabilities or a full supply-chain scan.

| Maintainer advisory | Version comparison | Candidate reachability |
| --- | --- | --- |
| [RSA parsing double-free, GHSA-8q93-f6xh-4f6f](https://github.com/apple/swift-crypto/security/advisories/GHSA-8q93-f6xh-4f6f) | 4.5.0 matches the affected range; 4.5.1 fixes this advisory. | Affected RSA APIs belong to CryptoExtras, which the source product graph does not select. |
| [VOPRF input length, GHSA-jwv7-rv4f-rff2](https://github.com/apple/swift-crypto/security/advisories/GHSA-jwv7-rv4f-rff2) | 4.5.0 matches the affected range. | CryptoExtras-only VOPRF APIs; no corresponding import or call found. |
| [Scrypt memory limit, GHSA-c24m-vphm-p22w](https://github.com/apple/swift-crypto/security/advisories/GHSA-c24m-vphm-p22w) | 4.5.0 matches the affected range. | CryptoExtras-only API; no Scrypt call found. A patch to 4.5.1 alone does not remove every version match. |
| [X25519 low-order keys, GHSA-rch3-xxjq-365j](https://github.com/apple/swift-crypto/security/advisories/GHSA-rch3-xxjq-365j) | Package version matches the advisory range. | The advisory explicitly excludes Apple-platform CryptoKit. |
| [X-Wing length validation, GHSA-9m44-rr2w-ppp7](https://github.com/apple/swift-crypto/security/advisories/GHSA-9m44-rr2w-ppp7) | Fixed in 4.3.1; pin 4.5.0 is above the fix. | No affected version match. |
| [ASN.1 parsing, GHSA-w8xv-rwgf-4fwh](https://github.com/apple/swift-asn1/security/advisories/GHSA-w8xv-rwgf-4fwh) | Pin 1.7.1 is above the stated 1.3.1 fix. | No affected version match. |

The app directly selects only Supabase and PostHog products. A cached Supabase checkout was verified at the exact pinned revision `b118484ae0eb4a6b6ce1b216711d660baf6ec1aa`; its Auth target selects only the Crypto product, used for PKCE. The exact swift-crypto checkout was verified at `1b6b2e274e85105bfa155183145a1dcfd63331f1`; its ordinary Crypto target excludes BoringSSL on Apple platforms. No app, extension or Supabase source imports CryptoExtras or calls the affected RSA, VOPRF or Scrypt APIs. Release product/symbol inspection can corroborate this source-based exclusion.

No published advisories were listed on the inspected maintainer pages for [Supabase Swift](https://github.com/supabase/supabase-swift/security/advisories), [PostHog iOS](https://github.com/PostHog/posthog-ios/security), [swift-http-types](https://github.com/apple/swift-http-types/security/advisories), [swift-clocks](https://github.com/pointfreeco/swift-clocks/security/advisories), [swift-concurrency-extras](https://github.com/pointfreeco/swift-concurrency-extras/security/advisories) or [xctest-dynamic-overlay](https://github.com/pointfreeco/xctest-dynamic-overlay/security/advisories). QA-only Node/Deno package pins are separate tooling and are not embedded in the iOS app. No dependency update or third-party source upload occurred.

## Local evidence and pending gates

- A local inline Python scan inspected 1,066 tracked UTF-8 files up to 4 MiB for private-key markers, OpenAI/Supabase-secret/GitHub/AWS credential patterns and decoded service-role JWTs. It emitted counts, paths and categories only. It found no matching credential values. Three PEM markers were parser/synthetic-invalid-test text, with no valid encoded private-key body. This scan did not inspect all Git history or ignored credential files.
- Executed `plutil -lint` against the main Info.plist, app privacy and both entitlements, widget Info.plist/privacy, share Info.plist/privacy/entitlements, and notification-service Info.plist: **10/10 syntax checks pass**.
- Executed `git diff --check -- testMugshotTests/MugshotAnalyticsTests.swift`: **PASS** for the test-only regression change.
- The coordinated parent run reports `full-static`: **16 pass, zero failures, one optional SQL-parser skip**. Its disposable 190-migration QA replay succeeds with zero users and zero schedules. The first hosted SQL execution reports **63/66**, with three notification assertions under triage for the November 30 contract; that suite is not recorded as passing or as three confirmed product defects.
- Source/graph inspection used `rg` over auth, analytics, media, notifications, location and recovery; `git rev-parse HEAD` and `git show <pinned revision>:Package.swift` on cached public dependencies; and the official advisory links above. The GitHub connector refused its advisory-API endpoint, so public maintainer pages supplied the advisory evidence.
- **PENDING, parent-owned:** remaining static/backend/native suites; Release compile/profile/resource/entitlement inspection; exact-source Simulator and connected-iPhone journeys; production APNs and physical privacy/energy acceptance; and the final What to Test handoff. The analytics regression itself has valid RED and 12/12 GREEN evidence as recorded above.
- **NOT PERFORMED:** archive, export, upload, tester-group assignment, App Store submission, production backend mutations or real-user destructive fixtures.

Keep the beta recommendation on hold while required exact-candidate gates remain unresolved. An advisory version match with a documented unused product must remain visible maintenance work; it must not be summarized as either an exploitable app defect or an unconditional clean dependency scan.
