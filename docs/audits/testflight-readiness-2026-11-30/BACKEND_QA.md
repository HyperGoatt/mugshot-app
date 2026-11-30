---
document_type: historical
status: in-progress
---

# Disposable backend and deployed-contract evidence

## Identity, isolation and cleanup

The approved data-free branch `testflight-readiness-2026-11-30` was created at
2026-11-30 20:18:46 UTC. Its branch identity and nonproduction project reference
were checked before every mutation. Initial inspection found zero Auth users,
profiles, Storage objects and active delivery schedules. Only synthetic accounts
and generated media entered this environment; production credentials and APNs
provider configuration were excluded. Production diagnosis remained read-only.

Automatic replay stopped at the historical Vault prerequisite after 113
migrations. The isolated replay used inert QA-only Vault configuration, the 188
current-main migrations and the two intentional held-work additions already
deployed in production. Transaction delimiters were adapted for the runner;
application function bodies were not rewritten. The compatible 190-migration
schema had zero active schedules before tests and at final inspection. The
management status remained `MIGRATIONS_FAILED` from automatic replay; that status
is not presented as a successful automatic deployment.

After the final native Home test passed, deletion returned success. A fresh
branch inventory at **2026-11-30 21:14:26 UTC** contained **only main**. The branch
was removed in under one hour, within the approved 24-hour limit. The quoted
Micro compute rate was **$0.01344/hour plus usage**; this report does not claim an
invoice total. [Current Supabase pricing](https://supabase.com/docs/guides/platform/manage-your-usage/branching).

## Results

| Check | Actual result | Evidence boundary |
| --- | --- | --- |
| Hosted SQL contracts | 66/66 PASS | Three stale consent/delegation assertions were repaired without changing guards or production behavior. |
| Repeatable synthetic seed | PASS twice | Cafe insertion now checks fixture existence before the admission trigger; fixed IDs and final conflict handling remain intact. |
| Auth, API, Storage and trust | PASS | Synthetic sessions, profile setup, cafe/visit writes, duplicate identity, ownership, audience denial and protected-media access. |
| Home/Recipes | PASS | Six templates, immutable versions, CAS/conflict/idempotency, private media, audience and block boundaries, explicit sharing and export. |
| People and invitations | PASS | Contact enrollment/matching, opt-out, block, invitation resolution/revocation/expiry and discovery kill switch, with QA-only secrets. |
| Export and deletion | PASS | Step-up verification, synthetic account/media removal, worker completion and repeated acknowledgement. |
| Native hosted Home | 1 executed, 1 PASS | Actual Swift SDK authentication, workspace/media sync, version read, conflict recovery, photo-free Home publication and local account invalidation. |
| Real PostgreSQL concurrency | 5 suites / 140 checks PASS | Groups 32, inbox 29, owner preview 31, smart copy 31 and base Mugsy 17. Separate local clusters were stopped and removed. |

The first native hosted attempt crashed during host bootstrap before executing a
test, with an SDK URL-host precondition. This is retained as a harness failure,
not a product RED or acceptance result. A separately copied Simulator test host
used verified QA URL/key values in Info.plist, an empty PostHog token and isolated
in-memory test Auth storage. Its opt-in hosted test executed and passed. No
production app configuration was changed by this fixture repair.

Private local evidence includes `hosted-contracts-final.log`,
`qa-repeat-seed-green.log`, `hosted-trust.log`, `hosted-home.log`,
`hosted-people.log`, `hosted-deletion.log`, `native-home-info-runtime.xcresult`
and the five `*concurrency.mjs.log` files in
`.codex/testflight-readiness-2026-11-30/`. Credentials, raw result environments
and actor data remain excluded from Git.

## Source and deployed compatibility

The initial inventory is **188 source / 190 deployed migrations**. The two
intentional deployed additions remain held source work:
`20261102160000_optional_coffee_assistance` and
`20261105183000_home_workspace_deletion_controls`. They were replayed only to
model the deployed superset. None of the 12 held PRs was merged or credited as
candidate feature evidence.

All four important Home RPC definitions match between production and QA. A
broader read-only comparison found the same **353 public/app_private function
signatures**, with **349 identical definition hashes**. Three additional
definitions differ only in trailing whitespace. Their production-only
`service_role` ACL entries do not add client access.

The remaining difference is substantive: deployed `resolve_cafe_summary` runs
with caller permissions, while the canonical source runs as a definer with
explicit catalog and visit visibility predicates. Authenticated callers cannot
access its sealed private helper. A narrowly scoped, read-only authenticated
empty-name invocation reproduced **42501: permission denied for schema private**
without requesting user data. The client catches this optional enrichment error.
PR #125's forward repair passed 37 focused checks and required CI, then merged.
After the owner's explicit approval for only this SQL repair, it was applied as
**20261130220038** with identical reviewed bytes. The actual function now matches
the canonical QA definition, and the authenticated empty-input probe succeeds.
All 26 protected-relation fingerprints, complete owner/ACL metadata, helper
denials, storage visibility and Mugsy controls are unchanged. Production is now
at **191 migrations**; source is **189**, retaining exactly the two intentional
held-work additions as deployed-only history. [Exact receipt](RESOLVER_DEPLOYMENT_RECEIPT.json).

The authenticated-definer advisory count increases from 237 to 238 for this
intended public facade. Anonymous-executable count stays 30 and the resolver's
anonymous execute privilege stays false. Keep the explicit viewer filters and
sealed helpers; do not widen grants merely to hide an advisory.
[Advisor explanation](https://supabase.com/docs/guides/database/database-linter?lint=0029_authenticated_security_definer_function_executable).

Stored migration-statement hashes also differ between historical and canonical
replay representations. The audit does not claim byte-identical migration
storage or infer that every deployed contract was tested from the QA schema.

## Production and distribution boundaries

Read-only control inspection confirms Mugsy SHADOW, its original November 25
observation start and an empty pilot. The original policy review is earliest
December 2 at 2:38 PM Eastern; smart-copy review is earliest December 7 at
2:53 PM Eastern. Neither automatically enables sending or prevents a compatible
client from entering private TestFlight. Production APNs, processed-build upgrade
and exact-build tester acceptance remain separate gates.

## Final-static lifecycle fixture reconciliation

The final static run retained in
`.codex/testflight-readiness-2026-11-30/final-full-static.log` failed its
hermetic lifecycle runner with P0001, **Friend activity wrapper lost independent
consent or private delegation**. This is a test-fixture era mismatch: the runner
isolates July lifecycle behavior and selected September definitions, while the
shared SQL contract had begun requiring November's notification-group wrapper.
It is not a reproduced product defect or a new production permission failure.

The lifecycle SQL keeps its mapping, privacy, eligibility, idempotency, trigger,
ownership and grant assertions. It inspects November's private mapping delegate
when present and the original inline mapping otherwise. All 36 original
exception assertions remain across the split contracts.

The mandatory `notification_group_lifecycle_security.sql` now owns the
current wrapper/delegate checks and composed preference behavior. The existing
`check-notification-groups.mjs` always executes it against
`createNotificationGroupsFixture` and the actual November migration.
It requires sealed anonymous/authenticated access to both private functions,
all eight lifecycle mappings, Friend activity OFF, Reminders-only transport,
explicit social ON, unknown-kind denial, legacy category narrowing, and
preservation of Reminders when social turns OFF. Missing current contracts
fail; no current check is skipped because the old fixture lacks November.

| Focused command | Actual result |
| --- | --- |
| `node qa/pglite/check-collaborative-activity-lifecycle.mjs` | Exit 0; lifecycle, transfer, deletion, privacy, idempotency and grants PASS. |
| `node qa/pglite/check-notification-groups.mjs` | Exit 0; all 99 existing checks PASS, plus the mandatory composed lifecycle SQL contract PASS. |

Focused logs are `lifecycle-fixture-era-green.log` and
`notification-group-lifecycle-green.log` in the same ignored audit folder.
The full-history hosted runner discovers the new SQL file, but no new hosted
run or QA environment was created. The earlier 66/66 hosted result remains its
dated evidence and is not relabeled as a run of this changed test inventory.
The parent owns the complete backend rerun; the initial final-static failure
and its separately continuing Swift compile remain distinct results.

This amendment changes tests and verification evidence only. No app, production
migration, backend policy, held feature, production data or delivery control was
changed. This lane ran no Xcode, Supabase or live PostgreSQL operation and made
no Git/index/push change.
