---
document_type: historical
status: snapshot
date: 2026-11-30
---

# Security and release boundary review

This review targets the current-main candidate starting at `ad321bb5694da39660e6a88b5e324552637bc45d` in `codex/testflight-readiness-audit`. It applies ECC security review, click-path tracing and verification principles. Held Home V4, Pocket Sip, optional-assistant and premium-polish branches are excluded. Source review, local checks, hosted configuration, physical acceptance and TestFlight acceptance remain separate evidence.

**Final local checkpoint:** signed Release source `68a81eb` and its four packaged
products pass inspection; full-static at `a43efc5` passes 16/0/1. The separately
approved PR #125 production repair is applied and verified. Physical acceptance
and one unattributed Journal accessibility diagnostic keep the release **HOLD**.
[The candidate manifest](CANDIDATE_MANIFEST.json) and
[signed package receipt](RELEASE_PACKAGE.json) supersede earlier pending-package
statements. The predeployment sections below retain their original sequence and
are not a claim that production remains unrepaired.

## Findings and disposition

| ID | Severity | Finding | Disposition |
| --- | --- | --- | --- |
| SEC-001 | P1 privacy | Opening an owned Nearby reminder passed the remote cafe UUID into the discovery analytics event, contrary to the living analytics identifier exclusion. | **LOCALLY FIXED:** valid native RED followed by **12/12 analytics GREEN**, with identifier serialization removed at the shared event boundary. |
| SEC-002 | P2 maintenance | The lockfile pins swift-crypto 4.5.0, which matches three advisories affecting its separate CryptoExtras product. Source graph review finds no CryptoExtras dependency or affected API call in this iOS candidate. | **No identified reachable iOS path:** exact source products inspected and final Release has no CryptoExtras dynamic linkage. A dynamic-link scan alone cannot prove static reachability. Compatible dependency maintenance remains tracked. |
| SEC-003 | P1 account isolation | A suspended place-import response inserted account A's cafe into account B's local state. | **LOCALLY FIXED:** actual-source RED; owner-activation, frozen bearer and durable first-owner fences; 13 native cases GREEN. Live adapter/hardware acceptance remains separate. |
| REL-001 | Release gate | Initial source used 0.5.3 (8), and the previous development installation was 0.5.3 (27). Candidate source and packages use 0.5.3 (28). | **PACKAGE VERIFIED:** all eight target/configuration pairs and all four signed Release products agree. Actual phone/upgrade acceptance remains open. |
| REL-002 | Release gate | The notification-service App Store profile was missing and has been provisioned with the existing distribution certificate. | **SIGNED PACKAGE VERIFIED:** all four exact App Store profiles/signatures pass, including the notification extension. No archive/export/upload performed. |
| REL-003 | P2 packaging | The app privacy manifest omitted existing container-file metadata and DEBUG elapsed-time API reasons. | **SIGNED BUNDLE VERIFIED:** C617.1 and 35F9.1 declared; packaged app manifest equals source, tracking/collection unchanged. |
| COMPAT-001 | P2 production contract | The inspected deployed cafe-summary resolver ran as an invoker while calling a sealed private helper; canonical source includes definer authority with explicit viewer filters. | **PRODUCTION VERIFIED:** separately approved [PR #125](https://github.com/HyperGoatt/mugshot-app/pull/125) applied as 20261130220038; 37 focused checks, canonical live definition, authenticated probe and all 26 protected-data fingerprints pass. Complete owner/ACL metadata, sealed helpers, storage visibility and SHADOW are unchanged. |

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

The three test changes pass `git diff --check`. The final parent-owned disposable hosted run passes **66/66 contracts, zero failures**, retained in `.codex/testflight-readiness-2026-11-30/hosted-contracts-final.log`. These corrected tests preserve the security/behavior contracts through the existing wrappers; no production behavior or migration was changed to obtain GREEN.

The first rerun stopped before executing tests because repeated deterministic cafe seeding fired `private.track_cafe_admission_v1` before `ON CONFLICT DO NOTHING` could skip an existing cafe. The retained `.codex/testflight-readiness-2026-11-30/hosted-contracts-green.log` records admission primary-key error `23505`. This is a QA fixture idempotency failure, not a reproduced application defect. `seed_alpha_contracts.sql` now filters the unchanged fixture values through `WHERE NOT EXISTS` before INSERT and retains the final conflict guard. Production trigger/RLS/migrations remain unchanged. Two repeated seed executions pass with unchanged fixture data, retained in `.codex/testflight-readiness-2026-11-30/qa-repeat-seed-green.log`. An earlier retry omitted the explicit QA flag and is recorded as harness setup failure, not product RED or a completed seed check.

Client tracing does not find the same deterministic-ID insertion path: `CafeStateService.setCafeState` delegates cafe resolution to `CafeService.findOrCreateCafe`, which first fetches an existing remote ID/identity, inserts a `SupabaseCafeInsert` payload with no ID field when necessary, and resolves a concurrent insert by re-reading identity. The fixed fixture IDs are not app write identifiers. This source conclusion does not replace the separate publication retry/ownership runtime checks.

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

The original `PendingPlaceImportCoordinator` late-owner hypothesis was reproduced
with an actual-source suspended-response harness and corrected; see
[the RED/GREEN and coverage record](PLACE_IMPORT_TDD.md). Source review alone
was not treated as reproduction.

## Packaging, privacy and compatibility

- Release uses `co.mugshot.app`, production APNs, Apple Distribution and the App Store profiles. Physical Debug uses `co.mugshot.app.dev`, sandbox APNs and Apple Development. Verify compiled capability, signed entitlement, bundle ID and registration environment together; development delivery is not production APNs acceptance.
- The new **Mugshot Notifications App Store** profile targets exactly `co.mugshot.app.notifications`, expires August 9, 2027, matches the available local signing identity and has distribution `get-task-allow=false`. The safe receipt `.codex/testflight-readiness-2026-11-30/notification-profile-receipt.json` records distribution and local identity match, with no added optional capabilities. Profile installation resolves the provisioning dependency; it does not establish a signed build or successful upload.
- Read-only `plutil` conversion of the project verifies **eight of eight** Debug/Release configurations across the app, widgets, share extension and notification service specify marketing version **0.5.3** and build **28**. These are prepared source values; no build-28 phone or TestFlight acceptance is claimed.
- The app, share extension and notification-service extension use consistent suffixes; the app/share group is `group.co.mugshot.app.candlewood`. Verify the signed group, pending-command ownership and real production-upgrade preservation. Do not uninstall the owner's app to simplify testing.
- The main privacy manifest declares UserDefaults reasons `CA92.1` and `1C8F.1`, no tracking, and the app's linked functionality/analytics categories. The share extension declares its app-group UserDefaults reason. The widgets manifest declares no collection. Plist syntax passes for all ten inspected Info.plist, privacy and entitlement files. Syntax is not privacy-label or archive validation.
- Preserve the declared iOS 18.5 deployment target and iPhone/iPad families. Do not treat a newer Simulator result as acceptance of every supported OS/device.
- Preserve notification registration/capability compatibility, owner-bound group/inbox RPCs, route version 1, artwork version 2, old reflection payloads, stored drafts/Home data and private-media authorization. Unknown artwork/backend capability must retain honest fallback.
- Production's accepted migration superset is not an instruction to rewrite source history or remove hosted migrations. Parent-owned inventory records the reviewed 188-source/190-hosted distinction, including the separate optional-assistance/deletion-control deployment. No backend changes were made by this lane.
- Keep both Mugsy shadow observation clocks and the empty ordinary-delivery pilot boundary unchanged. Installing a beta does not authorize engagement sending or count as physical version-two APNs receipt.

### Effective function compatibility

The parent compared **353 public/app-private functions in production and 353 in disposable QA**. Byte hashes match for 349. The four differing definitions are retained privately, mode `0600`, under `.codex/testflight-readiness-2026-11-30/{production-function-drift-private.json,qa-function-drift-private.json}`; raw definitions and configuration credentials are not copied into this report.

- `create_friendship_on_request_accept`, `get_mutual_friends` and `handle_new_user` have identical bodies after trimming trailing line whitespace. Their owners match. Production has an additional service-role execute grant, while anonymous/authenticated exposure remains unchanged. These are not new client capability differences.
- `resolve_cafe_summary` differs in security context and two visit predicates. Migration `20260713035201_phase_two_journal_data.sql` defines SECURITY DEFINER with `private.can_view_visit_as` in both visit reads. Migration `20260913191001_sprint1_cafe_catalog_admission.sql` adds `private.can_read_cafe_catalog_as` to the candidate cafe gate. The disposable replay helper removes transaction delimiters only; it does not rewrite this resolver's security context or predicates. QA therefore exercises the committed source behavior.
- Production instead has STABLE SECURITY INVOKER, retains the direct private catalog-helper call, and omits those two explicit visit predicates. Live read-only metadata confirms authenticated clients can execute the public resolver but have neither private-schema USAGE nor execute permission on `private.can_read_cafe_catalog_as`. The authenticated invocation below confirms a permission failure; implicit RLS does not make the existing public RPC callable.
- Live read-only policies show cafe reads use the public `can_read_cafe_catalog_v1` facade; visit reads combine the caller/`can_view_visit` policy with restrictive screening; cafe-state reads are owner-only. Those legitimate RLS facades do not themselves grant direct client execution of the private helper named in the invoker resolver.
- `CafeService.resolveSummary` is called by MapKit selection hydration. The caller retains usable MapKit selection on errors, so the confirmed impact is failed optional summary hydration, without reproduced broken logging, a privacy leak or data loss. Disposable canonical-summary success remains separate from production resolver acceptance.

The two separately deployed November migrations explain the accepted history superset. They do not explain away the older resolver's effective-function drift. Any repair must be explicit, source-controlled, forward-only and tested against the caller/stranger/Private contract rather than granting clients access to the private helper.

### COMPAT-001 proof and isolated repair proposal

A production read-only transaction used a five-second statement timeout, `SET LOCAL ROLE authenticated`, and `SELECT * FROM public.resolve_cafe_summary('') LIMIT 1`, followed by rollback. No account identifiers or user content were supplied or returned. The actual result is **42501: permission denied for schema private**, confirming failure at the intended public RPC boundary. No production mutation occurred.

[PR #125](https://github.com/HyperGoatt/mugshot-app/pull/125) isolates the repair from remaining client work. Its branch `codex/cafe-summary-authority-repair` starts from verified current main `ad321bb5694da39660e6a88b5e324552637bc45d`. RED checkpoint `9314519` is the test-only cherry-pick of `efb3995`; GREEN commit `dae760b1d54225ecf6779f4d77280ec831819c9e` contains the canonical forward definition, test integration and standalone deployment proposal/living documentation. The parent reviewed the complete diff, approved source scope and marked the PR ready. That transition triggered a fresh required check; the parent owns its final merge gate. Production authorization remains separate.

The one-function migration `20261130211840_restore_cafe_summary_authority` restores the exact canonical QA-tested SECURITY DEFINER definition, empty search path, catalog admission and both visit-visibility predicates. It preserves the public signature/defaults/results, function owner and full ACL, including production's existing service-role grant. It contains no helper grants, RLS/table changes, data writes, workers or schedules. Reviewed SQL SHA-256 is `94d1f4aa6f27ee398d23a009cfe8fec78bf82d7a576a3cbd0f33503b994cbb61`.

- `node qa/pglite/check-cafe-summary-repair.mjs --before-fix`: valid isolated RED, exit 1 with SQLSTATE 42501 at authenticated resolver execution.
- `node qa/pglite/check-cafe-summary-repair.mjs`: **37 checks PASS**, covering caller/friend/stranger/blocked aggregates and covers, private-heavy ranking, incomplete uploads, hidden unverified cafes, account flags, nil/anonymous/helper denial, canonical body equality, exact owner/ACL/config preservation, unchanged row fingerprints and repeat application.
- `./scripts/verify-no-simulator.sh backend`: **15 passed, zero failed, one optional pglast-parser skip**, including all fast checks, offline Deno checks and the full hermetic SQL suite. Documentation, Node syntax and whitespace checks also pass.

The focused fixture models private helper visibility/admission; the earlier 66/66 hosted run exercised the canonical function with real helpers. The new forward migration and read-only SQL contract have local execution evidence, without a new hosted replay. Logs are ignored under the isolated workspace's `.codex/cafe-summary-authority-repair-2026-11-30/`. [The standalone proposal](https://github.com/HyperGoatt/mugshot-app/blob/codex/cafe-summary-authority-repair/docs/audits/cafe-summary-authority-2026-11-30/README.md) records deployment/backup/snapshot and recovery gates without relying on uncommitted readiness documents. No production deployment, PR merge or TestFlight acceptance is claimed.

### Fresh read-only predeployment preservation snapshot

At **2026-11-30 21:42:04.802711 UTC**, a consistent REPEATABLE READ, READ ONLY transaction captured counts and whole-row MD5 fingerprints for **26 inspected owning relations**, plus the resolver definition/owner/complete ACL and sealed-helper permissions. Whole-row JSONB is hashed server-side in deterministic C-collation order; no raw user content or credential values are returned. The exact query, snapshot, raw tool receipt and comparison are retained only in ignored private files under `.codex/testflight-readiness-2026-11-30/cafe-summary-predeploy-20261130T214045Z/`, with a 0700 directory and 0600 files.

The resolver's definition, owner and entire raw ACL still match the earlier captured preimage byte-for-byte. Definition MD5 is `c3716d6242e943080494eb086b8532fe`; snapshot SHA-256 is `e2fb6212e16d237635af942771251cf0a0adfc8cfa69ec1a24d3284240b518fa`. Production remains at **190 migrations**, with the proposed repair absent.

The baseline contains **20 Auth users, 20 profiles, 109 cafes, 133 visits, 982 Activity events and 491 Storage objects**. Seven buckets retain three public/four private settings. These are database metadata fingerprints, not a backup of stored image bytes.

Mugsy remains **SHADOW**, with its original **2026-11-25 19:38:23.335458 UTC** start, **zero pilot members**, no disabled kinds, no circuit hold and no consecutive failures. The complete control-row hash remains `c57459c11a1cccc11ca916277ca5c5b2`. Ordinary live charges and acceptances are both **zero**; the separate existing diagnostic has one live charge. Preference/control and protected data fingerprints are retained for post-apply comparison. Operational shadow/device/activity rows are labeled separately so genuine concurrent activity can be investigated instead of automatically attributed to this function migration.

This is a fresh predeploy baseline, not post-deployment acceptance. No migration, preference, delivery or production data change was performed.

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

## Initial lane handoff — retained before final parent acceptance

- A local inline Python scan inspected 1,066 tracked UTF-8 files up to 4 MiB for private-key markers, OpenAI/Supabase-secret/GitHub/AWS credential patterns and decoded service-role JWTs. It emitted counts, paths and categories only. It found no matching credential values. Three PEM markers were parser/synthetic-invalid-test text, with no valid encoded private-key body. This scan did not inspect all Git history or ignored credential files.
- Executed `plutil -lint` against the main Info.plist, app privacy and both entitlements, widget Info.plist/privacy, share Info.plist/privacy/entitlements, and notification-service Info.plist: **10/10 syntax checks pass**.
- Executed `git diff --check -- testMugshotTests/MugshotAnalyticsTests.swift`: **PASS** for the test-only regression change.
- The coordinated parent run reports `full-static`: **16 pass, zero failures, one optional SQL-parser skip**. Its disposable 190-migration QA replay succeeds with zero users and zero schedules. The first hosted SQL execution reports **63/66**; after the fixture corrections recorded above the final run passes **66/66**, with the earlier failures preserved.
- Parent-owned real disposable Auth/Data API/Storage probes pass for backend trust, Home CAS/private photos/attachments/export, step-up deletion with repeated acknowledgement, and People matching/opt-out/invite expiry. These are isolated hosted-service checks, not native phone or TestFlight acceptance.
- The native hosted Home test passes **one executed, one pass, zero failures**, using an isolated copy configured through Info.plist. The initial environment-manifest attempt crashed before test execution and is invalid harness evidence, not product RED. The parent confirms the disposable branch was deleted and the project list contains only main at **21:14 UTC**; the final QA record had 190 migrations and zero active cron schedules. No further QA query or resource was opened by this lane.
- Five guarded local PostgreSQL concurrency suites pass **140 checks**: notification groups 32, inbox 29, owner preview 31, smart copy 31 and base Mugsy 17. This proves their tested competing-transaction behavior without exercising production delivery.
- The initial complete native unit run reports **624 executed: 618 pass, five fail, one skip**. Test-only maintenance fixes are prepared for the failing legacy expectations; the corrected broad run remains pending. The selected primary UI batch eventually completes **35 cases: 28 pass, seven fail, zero skips**. Its earlier 300-second MCP response timeout did not end execution and is not a separate product failure. [Cafe Session contract reconciliation](UI_CONTRACT_RECONCILIATION.md) distinguishes one obsolete automatic-restoration assertion from the separate explicit-Resume hypothesis awaiting runtime evidence.
- Source/graph inspection used `rg` over auth, analytics, media, notifications, location and recovery; `git rev-parse HEAD` and `git show <pinned revision>:Package.swift` on cached public dependencies; and the official advisory links above. The GitHub connector refused its advisory-API endpoint, so public maintainer pages supplied the advisory evidence.
- **PENDING, parent-owned:** corrected broad native unit coverage and final UI results; signed Release compile/resource/entitlement inspection; exact-source Simulator and connected-iPhone journeys; production APNs and physical privacy/energy acceptance; and the final What to Test handoff. The analytics regression itself has valid RED and 12/12 GREEN evidence as recorded above. The connected-iPhone backup/connection gate remains blocked pending a physical USB connection. The notification-extension profile is now installed, but essential runtime and packaging gates remain open.
- **CLOSED:** the disposable QA branch was removed after native hosted acceptance, as recorded above. COMPAT-001 has its own production caller-context failure proof and independent repair proposal; production authorization, application and post-apply acceptance remain open.
- **NOT PERFORMED:** archive, export, upload, tester-group assignment, App Store submission, production backend mutations or real-user destructive fixtures.

## Final release checkpoint

- **PASS:** final full-static at `a43efc5`, 16 passed/zero failed/one optional
  parser skip, after repairing the isolated lifecycle fixture-era mismatch.
  The new current-history group contract remains mandatory in its own runner;
  no migration, policy or production behavior was changed for this tooling fix.
- **PASS:** baseline native maintenance 623/624 with one opt-in hosted skip;
  that hosted case separately passed. Recovery 11 methods/23 examples, build-8
  compatibility six methods/12 examples, all 13 import and 12 analytics cases
  pass within their named checkpoints. All 35 primary selectors have cumulative
  passing evidence, not one new all-green batch.
- **PASS:** final Release build/package at `68a81eb`: four valid distribution
  signatures and exact App Store profiles, version/build, expected entitlements,
  privacy manifest, catalog and 18 reviewed artwork assets. Four known diagnostic
  entry flags are absent. Production APNs receipt is not established by this.
- **PRODUCTION VERIFIED:** only the explicitly approved PR #125 SQL repair was
  applied, as `20261130220038`. Canonical definition and authenticated probe pass;
  owner/complete ACL, sealed helpers, all 26 protected relation fingerprints,
  bucket visibility and delivery controls/counts are preserved. Current inventory
  is 189 source/191 deployed. [Deployment receipt](RESOLVER_DEPLOYMENT_RECEIPT.json).
- **OPEN:** one anonymous Journal TextClipped diagnostic at `68a81eb`; Map,
  Feed and Saved stages and Saved XXXL pass. The framework supplies no element;
  no second source defect or global GREEN is inferred. Physical preservation,
  normal launch, system flows, performance and spoken accessibility remain
  blocked by Mac lock/CoreDevice loss. Earlier `727a3ec` build 28 is installed;
  the final verified Debug package is not installed.
- **NOT PERFORMED:** archive, export, upload, tester assignment, App Store
  submission or destructive real-user fixtures. No further production mutation
  is authorized. Actual TestFlight upgrade/APNs/feedback acceptance is later.

**Recommendation: HOLD.** The final local package passes, but essential physical
acceptance is missing. An advisory version match with a documented unused product
remains visible maintenance; this is neither an established exploitable app path
nor an unconditional clean dependency scan.
