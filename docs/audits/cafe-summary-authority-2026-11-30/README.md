---
document_type: historical
status: snapshot
date: 2026-11-30
---

# Cafe summary authority repair proposal

**Deployment amendment — November 30, 2026:** PR #125 merged as
`7fbdb353e9ff4322556104eba1d49160428a3b51` after required checks and review.
The owner explicitly approved only its SQL repair, which was applied as hosted
migration **20261130220038**. The proposed source timestamp 20261130211840 has
been renamed to that hosted version with identical SQL bytes, SHA-256
`94d1f4aa6f27ee398d23a009cfe8fec78bf82d7a576a3cbd0f33503b994cbb61`.
A completed physical database backup from **10:53:35 UTC** and a fresh
preservation snapshot preceded application. Readback at **22:01:17 UTC** matches
canonical definition MD5 `d410d4142c092676193ead561db25153`, and the
authenticated empty-input probe succeeds. Function identity, owner/complete
ACL, sealed helpers, all 26 protected-data fingerprints, Storage visibility
and delivery controls/counts are unchanged. Mugsy remains SHADOW with its
existing observation starts and empty pilot. Source has **189 migrations**;
production has **191**, retaining the same two intentional deployed-only
held-work additions.

[The deployment receipt](DEPLOYMENT_RECEIPT.json) records the verified evidence.
The original proposal below is retained as history, including its proposed
timestamp and then-open gates. Use the
[current release workflow](../../SUPABASE_RELEASE_WORKFLOW.md) for operations.
This metadata follow-up performs no deployment and establishes no iOS,
physical-device or TestFlight acceptance.

## Initial proposal — retained history

This focused branch starts from verified current main `ad321bb5694da39660e6a88b5e324552637bc45d`. It restores the public cafe-summary RPC's existing intended authority after confirmed deployed-function drift. It includes no iOS changes or held feature branches. **Prepared and locally tested; production deployment is not authorized or performed.**

## Confirmed failure and impact

Production `public.resolve_cafe_summary(text,double precision,double precision,text)` is STABLE SECURITY INVOKER but calls `private.can_read_cafe_catalog_as`. Authenticated callers can execute the RPC but have neither private-schema USAGE nor execute permission on that helper. A read-only production invocation, requiring no account or user content, confirms SQLSTATE **42501: permission denied for schema private**:

```sql
begin read only;
set local statement_timeout = '5s';
set local role authenticated;
select * from public.resolve_cafe_summary('') limit 1;
rollback;
```

No account identifiers or user content were supplied, and no rows were returned. The confirmed client impact is failed optional MapKit summary hydration: `CafeService.resolveSummary` calls this RPC and `MapTabView.hydrateSelectedCafe` catches errors while retaining the usable MapKit selection. This evidence does not establish failed logging, a privacy leak or data loss.

The owning July migration defines SECURITY DEFINER and explicit viewer predicates in both visit reads. September's catalog migration adds the admission predicate. The disposable QA replay retained that canonical definition and passed its 66-contract suite before deletion; its replay helper did not rewrite the resolver. Production's effective definition differs despite those migration records. The two separately deployed optional-assistance/deletion-control migrations explain the initial 188-source/190-hosted history superset, and do not explain this function drift. Do not delete history or integrate held features to align raw counts.

## Exact repair and preserved boundaries

[The forward migration](../../../supabase/migrations/20261130220038_restore_cafe_summary_authority.sql) contains one transactional CREATE OR REPLACE of the canonical QA-tested function definition:

Reviewed SQL SHA-256: `94d1f4aa6f27ee398d23a009cfe8fec78bf82d7a576a3cbd0f33503b994cbb61`.

- Preserve the public signature, defaults, result columns, STABLE volatility and empty search path.
- Restore SECURITY DEFINER so the existing trusted owner can call sealed private helpers.
- Preserve catalog admission and both `private.can_view_visit_as` predicates: candidate ranking and returned visit aggregates/covers. Keep favorite/want-to-try/visited flags scoped to `auth.uid()`.
- Preserve the function owner and entire ACL, including production's additional service-role execute grant. No GRANT, REVOKE, ALTER OWNER, RLS/table change, data write, worker or schedule is included.

The migration does not expose private helpers to authenticated or anonymous callers. Changing authority without both visit predicates, or granting private-schema access, is not an acceptable substitute.

## ECC RED to GREEN evidence

The test-only RED checkpoint is `9314519`, cherry-picked from `efb3995`. The focused PGlite fixture reconstructs the inspected invoker definition and sealed-helper permissions, then performs the authenticated RPC call. It uses the existing pinned PGlite dependency; no dependency version changes are included.

| Check | Exact command | Result |
| --- | --- | --- |
| Production-shaped RED | `node qa/pglite/check-cafe-summary-repair.mjs --before-fix` | Exit 1, SQLSTATE 42501 at authenticated resolver execution. |
| Forward-repair GREEN | `node qa/pglite/check-cafe-summary-repair.mjs` | Exit 0, 37 permission, visibility, aggregate, grant and preservation checks pass. |
| Full local backend/static checks | `./scripts/verify-no-simulator.sh backend` | Exit 0: 15 passed, zero failed, one optional SQL-parser skip. |

The 37 checks cover owner/friend/stranger counts, ratings and latest visible covers; incomplete uploads; hidden visit counts not affecting candidate selection; unverified cafe denial to another owner; account-specific flags; blocked-user zero aggregates/covers; nil-subject emptiness; anonymous RPC and both direct-helper denials; exact owner/ACL/config preservation with an existing service-role grant; canonical source-body equality; unchanged cafe/visit/state/admission fingerprints; and repeat-application metadata/data preservation.

The resolver-focused fixture models the private helper visibility/admission contract. It does not independently re-establish every screening/moderation helper implementation. The earlier hosted suite exercised canonical source with real helpers; the newly added read-only SQL contract passes locally but has not been run on a new hosted branch. No paid QA environment was reopened. Local logs are ignored under `.codex/cafe-summary-authority-repair-2026-11-30/`.

The backend run includes all fast repository checks, offline Deno type/unit checks and the complete hermetic PostgreSQL suite with the new 37-check runner. The optional Python `pglast` parser is unavailable; the new migration and SQL contract are executed by PGlite. No Xcode build or production mutation is part of this backend-only verification.

## Deployment decision and recovery

**Hold this PR for review.** Merge approval, explicit production-deployment authorization and post-deployment acceptance are separate decisions. Follow [the Supabase release workflow](../../SUPABASE_RELEASE_WORKFLOW.md), with this exact scope:

1. Review the complete PR and green checks. Confirm the current production definition, owner and ACL still match the inspected failure, so a later change is not overwritten.
2. Obtain explicit authorization for only `20261130211840_restore_cafe_summary_authority`. Confirm a completed database physical backup and record fresh protected row counts/fingerprints. Existing history extras remain accounted for.
3. Apply only the reviewed forward function migration through the recorded migration workflow. A general push must not introduce other pending source migrations or remove deployed extras. No worker, consent, pilot, shadow clock or delivery change is part of this repair.
4. Read back the definition, owner, ACL and empty search path; require both visit predicates, authenticated-only client RPC execution and sealed helpers. Repeat the authenticated empty-input call and require an empty success result, with no user fixture.
5. Compare protected counts/fingerprints and record the actual hosted migration version and source hash. Acceptance of this server repair does not accept an iPhone candidate or a TestFlight build.

DDL failure must roll back the migration transaction. The pre-repair definition/ACL/owner are retained privately as a recovery reference; restoring that exact definition also restores the known hydration failure. If unexpected authorization or data changes appear, stop rollout and review recovery explicitly. Never widen helper permissions to hide a failure.

**Open gates:** parent review and PR checks, any additional hosted acceptance requested by that review, completed predeploy backup/snapshot, explicit production authorization, application and read-only post-apply proof.
