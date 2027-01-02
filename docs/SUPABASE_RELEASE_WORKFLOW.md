---
document_type: living
status: current
last_verified: 2027-01-01
---

## Cafe location review candidate — 2027-01-01

The [link migration](../supabase/migrations/20270101184233_cafe_place_links.sql)
and [focused contract](../supabase/tests/cafe_place_links_contract.sql)
are local only. Testing used isolated PostgreSQL 17, representative catalog
and admission fixtures and concurrent sessions. Full hosted replay,
deployment and authenticated acceptance are open. Preserve release holds
on other migrations and inspect the target plan before applying anything.

Use independently sourced public business information. Skip personal pins,
test data and uncertain locations. Use the full branch address, including
suite, and only a confirmed branch-specific phone. Keep private inputs
and results outside Git. The optional [lookup](../scripts/cafe_place_matching/lookup.py)
requires a separate API-restricted server key and an approved project.
Google documents the [IDs-only field mask](https://developers.google.com/maps/documentation/places/web-service/text-search#fieldmask).
The tool requests only IDs and the next-page token. It never follows a
second page, issues a Details request or writes to the database.

```sh
umask 077
python3 -B scripts/cafe_place_matching/lookup.py --key-file "$KEY_FILE" < "$BRANCHES" > "$EVIDENCE"
python3 -B scripts/cafe_place_matching/matching.py < "$ALL_ROWS" > "$DECISIONS"
python3 -B -m unittest discover -s scripts/cafe_place_matching
```

Use a private key file with mode 0600 or 0400. Supply a JSON array of
objects with `key` (C001 through C124), `brand`, `street`, `city` and
optional E.164 `branch_phone`. For the classifier, join the returned
evidence to **all** catalog keys, including skipped rows. Add `legacy_id`
for collision checks, `url_ids` for branch-published links and
`reviewed_ids` only after independent branch verification. Mark any
unresolved query or location conflict `incomplete`. Keep duplicate claims
on every affected row. Review every decision before approval.

Only the service role can stage a candidate with
`stage_cafe_place_link_v1(cafe_id, apple_id, google_id)` and decide its
returned UUID with `review_cafe_place_link_v1(candidate_id, approve)`.
Reject a withdrawn link before approving a replacement. Pending links age
out after 30 days. Recheck accepted links within 12 months. A storefront
change holds its links. Exact external pairs can attach after the first
provider attestation. An alternate-provider retry reuses the same cafe.
The existing cafe UUID continues to own all saved and social records.

The authenticated `get_cafe_place_link_v1` checks the account header,
visibility, collisions, expiry and individual reports. The authenticated
`report_cafe_place_link_v1` hides the exact verified link for its reporter.
`propose_cafe_place_link_v1` keeps suggestions private with a ten-per-hour
limit per account. An identical retry reuses the pending suggestion.
Inspect private reports and current suggestions as a privileged reviewer.
Neither action automatically confirms a link. Account deletion cascades
through reports and suggestions. A deployment does not publish a batch.

The [build 81 pilot](LOCAL_CONFIG_SETUP.md) requires no new Supabase
contract. The Overture index stays on device. Apple area searches do
not create catalog rows. Automatic matches, local flags and picker corrections
stay outside the review tables. When the lookup function is available,
its result takes precedence. A successful null reply can represent a
suppressed link and must prevent automatic fallback. Only a missing
function permits the signed-in pilot to substitute a local lookup.

## Friends Feed contracts deployed — 2026-12-31

The owner authorized [linked orders and rating privacy](LINKED_ORDERS.md)
for build 75. The production dry run listed only `20261231185500` and
`20261231185600`. Those migrations applied in order and the next dry run
was clean. Production and temporary QA reached 196 versions. The two
November production-only versions documented below matched their held
sources after normalizing whitespace and separators. Both were preserved.
The unrelated Home library change `20261221215809` stayed out of the
release and the matching hosted tests.

A disposable branch without production data replayed the deployed history
using inert scheduler credentials and inactive jobs. Both new contracts
passed. Of 69 hosted contracts, 66 passed. The three failures also reproduced
before these migrations locally, covering default friend-post notifications,
badge revalidation and collaborative list push preferences. None of those
paths changed in this release. Four synthetic Auth sessions exercised
the live API on the isolated branch, including invitation retries, joining
three posts, outsider denial, leave and decline, and rating redaction.
The temporary branch was deleted and only the main project remained.

A completed 10:53 UTC physical backup preceded deployment. All 30 protected
relation counts and fingerprints matched across deployment, including
Storage, visits, reflections, comments and relationships. The capability
response, scheduler definitions, 24 Edge versions and existing function
grants were unchanged. Anonymous reads of the new link and Feed RPCs
returned 401. All eight new authenticated functions matched QA. All four
private tables have RLS and no direct client access. The advisors report
these four tables without policies and the eight authenticated functions
with definer privileges as intended. The two composite foreign keys use
existing indexes starting with visit ID. Monitor them and the two new
indexes after uptake. No test records were created in production.

To suspend linking, restrict the five link RPCs in a reviewed forward
migration. Keep memberships and rating privacy protections intact. Never
restore unrestricted legacy score reads for posts with withheld ratings.
Real-device multi-account acceptance and distribution remain open.

## Share sheet access

On 2026-12-31 the owner approved deployment of the separate
[share-social-post function](../supabase/functions/share-social-post/index.ts)
for development build 72. Version 1 is active in the private pilot. All eight
hosted files matched commit `3ae7ae9`. The app reader and worker stayed at
version 3. The deployment changed no tables, secrets, schedules or billing.

The endpoint rejected missing and malformed passes with HTTP 401 and GET
with HTTP 405. After a fresh launch on the paired iPhone, the signed-in
app's grant request returned HTTP 200 in 405 ms. This measured authorization
only. It created no paid job. The existing account, opt-in and $10 monthly
ceiling were unchanged. Verify a new share separately on each platform.
See [device checks](SOCIAL_IMPORT_PILOT.md#testing-enhanced-imports).

Only deploy the new function for the approved private pilot. Keep the
existing reader's JWT verification enabled. The new endpoint performs its
own authentication for two credential types. Only a valid signed-in user
with an enabled consent version can request a pass. The handler checks
the user with Auth and asks the existing RPC for the status of a fresh
random job ID. Only an authorized missing ID qualifies. No job is created.
The server derives a project- and purpose-specific signing key using HKDF
from the existing dedicated worker secret. The 24-hour pass permits only
queue, status, acknowledgement and cancellation for that actor and consent.
The command still checks the live account, revoked consent, evidence
identity, pilot eligibility and shared monthly reservation where applicable.
It cannot change consent or call the synchronous model path.

Check anonymous requests, stale and cross-owner passes, revocation, missing
configuration, malformed evidence and replay before rollout. The client
falls back to the original app route when sheet access is unavailable.
To roll back, disable only the share endpoint. Keep the authenticated
reader, worker and cleanup schedule available for outstanding jobs.

## Private social import pilot

On 2026-12-31 the owner authorized enhanced imports for private testing on
development build 71. The initial deployment applied migrations
`20261222163635` and `20261231000000`. Both functions match the sources
at `b9186e4`. The Supabase queue, worker and expiry schedules are active.
The server uses pilot mode and the existing OpenAI project. One signed-in
account qualified and enabled the setting on the iPhone.

The [monthly pilot migration](../supabase/migrations/20261231175100_social_read_monthly_pilot.sql)
raised the shared social-import ceiling to $10 per UTC calendar month.
The operator switched only the approved account to `monthly_only` with
no count or expiration. The original opt-in, paid job and 206 microdollars
of usage survived the change. The account can switch to device-only
processing at any time. General release and its $25 ceiling remain off.

Verified row security on all six private tables and service-only access
to all six public RPCs. Both functions rejected unauthenticated calls.
The scheduler picked up a synthetic job submitted through the database
command with the active consent version. GPT-6 Luna returned the cafe,
drink and all three quantities shown only in the test image. The ledger
settled 206 microdollars for one call. Replaying the job returned the same
result without a second reservation. Dispatch removed the evidence and
acknowledgement cleared the result. This test did not use a real post or
write a library item. The owner then confirmed a real cafe and recipe on build 71.
Physical acceptance for the new extension, the blinded benchmark and
wider release review remain open. See [device checks](SOCIAL_IMPORT_PILOT.md#testing-enhanced-imports).

### Deployment and rollback

1. Validate the original budget migration, the
   [job migration](../supabase/migrations/20261231000000_intelligent_social_read.sql)
   and the monthly pilot migration in order on a disposable instance.
   Require pgmq, pg_cron, pg_net and
   Vault. Check private schema grants, RLS, expiry, account erasure,
   concurrent admission, service-role-only RPCs and both cron schedules.
2. Deploy the authenticated [reader](../supabase/functions/read-social-post/index.ts)
   and the [worker](../supabase/functions/process-social-post/index.ts)
   together only for an approved environment. Set the Vault entry
   `mugshot_social_read_worker_url` to that project's HTTPS function URL
   ending in `/functions/v1/process-social-post`. Set
   `mugshot_social_read_worker_secret` and server-only
   `SOCIAL_READ_WORKER_SECRET` to the same dedicated 32–512 byte ASCII
   secret. The worker validates this bearer itself. Never reuse the service
   key. Keep `OPENAI_API_KEY` on the server. Verify unauthenticated,
   wrong-owner and anonymous requests fail before processing.
3. Keep `SOCIAL_READ_ENABLED` off by default. The policy in
   `private.social_read_policy` starts in pilot mode with no accounts.
   Existing grants keep their count and expiry on upgrade. For an approved
   ongoing pilot, set `monthly_only` to true and both `allowance` and
   `expires_at` to NULL on that account's `private.social_read_budget`
   row. Preserve prior job IDs. New monthly checks use the indexed charge
   records for replay protection. Release mode requires a separate decision.
   Both movie and shared-link calls reserve 10,000 microdollars against
   one UTC month under a row lock. The pilot cap is $10 and the release
   cap is $25. Valid usage releases the difference once. Uncertain
   outcomes retain the full reservation. Verify the configured Luna
   model, prices and token bounds before enabling or changing inference.
   Keep the ledger intact on rollback.
4. The reader queues only random handles in `mugshot_social`. A fast
   worker can start on enqueue. A minute schedule recovers unclaimed
   work. A pre-dispatch lease can expire. A dispatched call cannot
   be replayed. Verify actual delivery, lease recovery, cancellation
   during inference and the independent minute purge of expired data.
   Dispatch erases queued evidence. Acknowledgement, cancellation or
   expiry clears results. The job lifetime is at most 24 hours.
5. To end an individual grant, revoke that account's pilot access.
   To stop all admission set policy mode to `off` and disable the function
   switch. Keep authenticated cleanup paths and the sweep running.
   Confirm that no unattended inference remains and that native reading
   still works. No function retrieves arbitrary media URLs.

For local verification use `node qa/pglite/check-social-jobs.mjs`,
the isolated PostgreSQL concurrency check in `qa/pglite` and the
Deno tests under `supabase/functions/read-social-post`. The local queue,
scheduler and provider stand-ins do not establish hosted delivery.

## Private social analysis pilot — candidate, 2026-12-22

> Historical plan. The [December 31 deployment](#private-social-import-pilot)
> supersedes the activation and budget status below.

[Migration 20261222163635](../supabase/migrations/20261222163635_private_social_read_budget.sql)
and [read-social-post](../supabase/functions/read-social-post/index.ts)
are local candidates. Neither has been deployed. The existing Debug share
and on-device preview work without them. They provide no social video
access, storage bucket, background worker or new public library route.

- Run `node qa/pglite/check-social-read.mjs` and the isolated Deno tests
  under `supabase/functions/read-social-post`. Verify concurrent reservations
  on disposable PostgreSQL. Twelve identical attempts took one slot. Twelve
  different jobs then consumed only the two remaining slots.
- The gateway requires a JWT. The function verifies it with Auth, rejects
  anonymous and inactive accounts and requires the submitted owner to match.
  Only the service role can call `public.reserve_social_read_v1`. A null job
  checks eligibility. A new job spends a slot atomically before inference.
  A repeated job, missing grant, expired grant or deleted account is denied.
  The closed default has no grants. No client role can access the table.
- Each operator-approved pilot row in `private.social_read_budget` has an
  expiry, an allowance from 1 to 25 and opaque job IDs. This is a request cap.
  It does not set an OpenAI dollar limit. Ambiguous failures retain the slot
  to prevent an automatic second charge. An expired row is inactive. Delete
  pilot rows at closeout. Hard account deletion cascades to the row.
- Require explicit hosted approval, appropriate source and processor rights,
  retention review and an approved spend allowance before enabling a real
  account. Keep `SOCIAL_READ_ENABLED` off and the mobile compilation condition
  `MUGSHOT_SOCIAL_READ_PILOT` absent until then. The function reads a
  server-only `OPENAI_API_KEY`. Never embed it in the app, extension or logs.
  This pilot is independent of retired moderation automation.
- For an approved environment, verify disabled and unauthorized responses,
  the eligibility check, opt-in, duplicate denial, deletion and a valid
  response before any rollout. Disable the function switch and revoke the
  grant to halt new inference. The local share reader remains available.
  See [source gates and data flow](SOCIAL_IMPORT_PILOT.md).

## Home recipe activity compatibility

The [activity migration](../supabase/migrations/20270102030901_home_recipe_activity_compatibility.sql)
follows the December library writer. Both are unapplied. The local
[contract](../supabase/tests/home_recipe_activity_compatibility.sql) runs
with `node qa/pglite/check-home-recipes.mjs` and passed on in-memory
PGlite 0.3.14. The existing readiness RPC checks for the library writer
and cannot attest to the new migration. Verify older v1 and v2 saves
against a document written by a current client. Check folders, favorites,
Next up, batch references, selected photos, protected directions and step
links. A current writer must still be able to clear optional values.
Repeat on an isolated hosted project with account changes, conflicting
writes and private photos before any distribution change. Deployment
requires separate authorization and a reviewed plan. Keep all other
migration holds in place.

## Home recipe library compatibility — candidate, 2026-12-21

[Migration 20261221215809](../supabase/migrations/20261221215809_home_recipe_library_compatibility.sql)
adds an authenticated owner capability check, a versioned writer and a
before-update trigger. It has **not been deployed**. It adds no bucket,
anonymous access, direct table writes, schedule or public recipe projection.

1. On a disposable database, run the baseline Home migrations and the
   [compatibility tests](../supabase/tests/home_recipe_library_compatibility.sql).
   `node qa/pglite/check-home-recipes.mjs` includes that contract.
2. On an isolated hosted project, verify that `home_recipe_library_ready_v1`
   is true only for the current owner. Exercise `save_home_workspace_v2`
   with private media, stale revisions and a repeated operation. Confirm
   legacy writes preserve the collection and captions of surviving sips,
   leave deleted sips absent and retain the 8,000,000-byte limit.
3. Verify the projected recipe and sip as owner, friend and outsider.
   Confirm that uploaded originals and private replacements are owner-only.
   Test an interrupted download, account switch, export and deletion.
4. Require separate production authorization and a reviewed dry run before
   any deployment. Check function grants and revision behavior after rollout.
   Enable the [app preview](HOME_RECIPES_IMPLEMENTATION.md) for distribution
   only after compatibility and device acceptance. If intake must pause,
   disable sharing or the new app route. Retain the compatibility trigger
   while any stored library depends on it.

## Cafe summary authority repair deployed — 2026-11-30

A read-only authenticated invocation reproduced PostgreSQL 42501 in production
`resolve_cafe_summary`: its invoker definition called a sealed private helper.
PR #125 passed 37 focused checks and required CI, then merged as
`7fbdb353e9ff4322556104eba1d49160428a3b51`. The owner explicitly approved
only its SQL repair. Hosted migration
`20261130220038_restore_cafe_summary_authority` restores canonical SECURITY
DEFINER authority, the empty search path, catalog admission and both explicit
visit-visibility predicates. The proposed source timestamp 20261130211840 now
follows the hosted version with identical SQL bytes, SHA-256
`94d1f4aa6f27ee398d23a009cfe8fec78bf82d7a576a3cbd0f33503b994cbb61`.

A completed physical database backup from **10:53:35 UTC** and a fresh
preservation snapshot preceded application. Production readback at
**22:01:17 UTC** matches canonical definition MD5
`d410d4142c092676193ead561db25153`; the authenticated empty-input probe
succeeds with zero rows. Function identity, owner, complete ACL, sealed helpers,
all **26 protected-relation fingerprints**, Storage visibility and delivery
controls/counts are unchanged. Mugsy remains SHADOW with the existing
observation starts and empty pilot. No worker, consent or delivery transition
is part of this repair.

Current inventory is **189 source / 191 production migrations**. The two
intentional deployed-only additions,
`20261102160000_optional_coffee_assistance` and
`20261105183000_home_workspace_deletion_controls`, retain their held source
work. Preserve those records; raw counts do not authorize history rewrites or
unrelated deployments. The authenticated-definer advisory increases from 237
to 238 for this intended facade; anonymous-executable count stays 30.

[The local deployment receipt](audits/cafe-summary-authority-2026-11-30/DEPLOYMENT_RECEIPT.json)
and [retained original proposal](audits/cafe-summary-authority-2026-11-30/README.md)
record the authorization, backup and post-apply proof. This metadata follow-up
performs no new deployment and establishes no iOS, physical-device or TestFlight
acceptance. Routine production diagnosis remains read-only.

## Smart reminder deployment — November 30

Deployed `20261130195351_mugsy_smart_copy_v2` and deliver-mugsy v4 at 2:53 PM
Eastern. Source retrieval matches all ten prepared files; the automatic worker
tick returns HTTP 200 with zero sends. Consent and original SHADOW controls
remain unchanged. [Deployment and phone evidence](MUGSY_SMART_REMINDERS.md#release-evidence)
records capability registration, preserved data and the catalog observation gate.

The [smart reminder contract](MUGSY_SMART_REMINDERS.md) defines the version-two
catalog/calendar rollout. Apply the reviewed migration before the updated Mugsy
worker, then verify private catalog counts, service/owner RPC ACLs, source hashes
and unchanged consent/attention controls. Preserve the original November 25
SHADOW clock and pilot allowlist. No migration or deployment promotes sending.
Updated installations register capability two without changing preferences;
older clients retain the reviewed version-one path. Record actual deployment
and phone evidence separately from the earlier rich-push acceptance below.

## Rich push and one-use owner-preview amendment — 2026-11-30

The rich-push candidate adds fenced legacy reflection route-expiry metadata and
private single-use internal preview grants. New service-only claim, revalidation
and completion interfaces bind one approved template and exact device, consume
the nonce before network dispatch and retain a real optional charge after an
ambiguous outcome. Normal claiming/recovery and retention/fatigue reporting
exclude diagnostics. No public recipient/copy creation endpoint or general
broadcast interface is added. Preview access also requires the existing worker
secret; that secret and APNs credentials remain server-side.

Validate disposable SQL and real-connection concurrency contracts, native bundled
resource/policy tests, worker authorization/provider failures and source/brand
checks before deployment. Deploy the source-matched migration and the affected
Mugsy/reflection/owner-preview workers; keep existing global mode, shadow start,
pilot allowlist and consent unchanged. Record provider acceptance separately from
hardware receipt. Routine production verification is read-only; grant creation
and its one real owner push are narrowly authorized by the user's explicit test
request. [Current contracts](NOTIFICATION_SYSTEM.md#rich-mugsy-pushes-and-owner-preview--2026-11-30)
carry the source, deployment and hardware handoff evidence.

Deployment completed November 30: hosted migration **20261130184337**, source SQL
SHA-256 `1fd7fa0fa4b433a7c29ada6d148f556a13b4ba30931b0ef88f46f5be9458e8b8`.
The CLI-created file was renamed to the hosted version with identical bytes.
Deployments are deliver-mugsy v3, deliver-reflections v10 and owner-preview v1.
The first Mugsy upload was rejected for a stale absolute import-map path and left
v2 active; explicitly supplying each relative deno.json path deployed successfully.
The source-matched bundles have no credential values; secrets remain in the
existing runtime/vault boundary. Preview readiness confirms both expected topics
without returning topic/key/token values.

Read-only preservation proof: control fingerprint `c57459c11a1cccc11ca916277ca5c5b2`,
preference fingerprint `c55763b0fdc1cff96bb0eaae20d8bc4e`, 20 profiles, 133 visits and
982 Activity events are unchanged. One owner request created one grant and one
accepted diagnostic/real budget charge, with zero ordinary engagement acceptances
and no unused valid grant. The worker response is HTTP 200/providerAccepted true;
no automatic retry or second test was sent. The destination is the normal owned
composer; the owner subsequently confirmed the artwork and Log a Sip tap destination.
New RPCs are service-only, direct client grant access
is denied and the sole security-advisor delta is the intentionally private
RLS-with-no-policy grant table
([advisory](https://supabase.com/docs/guides/database/database-linter?lint=0008_rls_enabled_no_policy)).
No new anonymous-executable advisory appeared. Native/hardware scope and the owner's confirmed
notification/tap acceptance are recorded in the notification contract.


## Activity inbox release amendment — 2026-11-30

Production migration `20261130164127_activity_reminder_inbox_v1` adds owner-scoped
list, unread, read, destination and Nearby enqueue acknowledgement interfaces,
private read receipts and a reviewed 32-template copy snapshot. It follows 128
disposable SQL and 29 real-connection concurrency checks. The CLI-created source
was renamed to its hosted timestamp with identical SQL bytes, SHA-256
`996a7a701ecf651fa44bdc52364c9f11a5f0b5c9c7082d99a5b66ef25c00a5bf`.
An expired connector confirmation made no schema change; the final retry
returned success and migration history confirms this version. Existing sender
controls and the SHADOW start remain unchanged. Routine production inspection
remains read-only; deployment is distinct from notification receipt, physical
acceptance and TestFlight. Current contracts and build 24 evidence are in
[Notification system](NOTIFICATION_SYSTEM.md#activity-inbox-amendment--2026-11-30).

Read-only post-deployment checks found all five new owner RPCs executable only
by authenticated clients, with empty search paths and live-account/header guards.
All three private tables retain RLS with no direct client SELECT/INSERT, and
private helpers/base export deny client execution. An anonymous HTTP request to
the unread RPC returns 401 / PostgreSQL 42501. The reviewed registry has 32
variants across eight families. Genuine history contains 12 legacy reflection
occurrences (nine Weekly Pour, three anniversaries) deduplicated from 24 sent
per-device receipts; no Mugsy, Nearby, shadow or nonaccepted rows leaked into it.

The control JSONB fingerprint remains `c57459c11a1cccc11ca916277ca5c5b2`:
SHADOW from November 25 at 19:38:23.335458 UTC, empty pilot and zero live charges.
Canonical counts remain 20 profiles, 133 visits and 982 Activity events. The
migration does not alter notification preferences; the audit's independently
shaped preference hash is not claimed as comparable to the earlier fingerprint.
Security-advisor deltas are the three intentionally inaccessible private tables
([RLS policy advisory](https://supabase.com/docs/guides/database/database-linter?lint=0008_rls_enabled_no_policy))
and five authenticated owner facades
([definer advisory](https://supabase.com/docs/guides/database/database-linter?lint=0029_authenticated_security_definer_function_executable)).
No new anonymous-executable finding appeared; owner/denial contracts and deployed
ACL inspection establish the intended RPC-only boundary.


## Notification group amendment — 2026-11-30

Owner-authorized migration `20261130145939_notification_groups_v1` provides the
minimal Reminders / Friend activity controls. Deployment follows 99 disposable
SQL checks, 32 real-connection concurrency checks and independent consent/ACL
review. Its source follows the hosted timestamp with identical reviewed bytes.
Read-only before/after comparison preserved existing member choices and all
rollout controls. New legacy preference rows default OFF, while stored choices
and explicit consent remain intact. The owner RPCs deny anonymous callers and
bind authenticated account headers; private state has no direct client policies.
See [current contracts and evidence](MUGSY_REMINDERS.md).

The backend remains in SHADOW from November 25 at 19:38:23 UTC. Simplifying the
settings does not restart the observation clock or authorize engagement sending.
Seven days, hardware acceptance and an explicit pilot/live decision still apply.
No archive, export, upload or TestFlight assignment was performed.

## Mugsy reminders release gates — 2026-11-25

The Mugsy candidate adds private attention policy, owner-scoped preference and
completion RPCs, and a secret-authenticated delivery worker. Source and hermetic
verification do not mean this schema or worker is deployed. Keep delivery controls
off while validating the pinned migration and deployed worker versions.

Production enablement requires an explicit release record, backup/recovery review,
source-matched deployment, at least seven days of shadow decisions, owner hardware
receipt/routing/pause acceptance, and a consenting pilot. Do not accelerate these
elapsed-time gates using simulated timestamps. No broadcast, email campaign or
TestFlight upload is part of this candidate. [Runbook](MUGSY_REMINDERS.md).

## Cafe verification incident handoff — 2026-10-30

Cafe verification diagnostics log only `cafe_verification_failed`, a bounded
phase/reason, and optional provider operation/numeric HTTP status. Keep JWT,
live-account and rate-limit enforcement active. Preserve the prior deployed
bundle for rollback; never bypass catalog verification to unblock a post.
Normalize Apple postal line breaks without accepting other control characters.
Temporary incident probes must require the existing administrator credential,
perform provider reads only, expose no credential/provider-content values, and
be removed after the controlled check. The final deployed entrypoint must match
the committed source and contain no diagnostic route.
Local tests and the production original-draft recovery boundary are recorded in
[the service incident record](audits/CAFE_VERIFICATION_503_2026-10-30.md).


Shared profile compatibility amendment (2026-09-28): migration
`20260928153756_tolerate_unlocated_profile_cafes.sql` filters cafes without
coordinates from the optional v4 `top_cafes` summary so already installed iOS
clients can decode a profile. It leaves the profile, published Mugshots, cafe
collection, authorization gates, and stored cafe data intact. The iOS model
also accepts optional coordinates. Production evidence showed the affected
profile and sip endpoints returning HTTP 200 with an approved account and
post; the top cafe had null coordinates. The focused hermetic contract and
native decoder test pass, and an isolated generic Debug app/test compile
succeeded. The broader static run hit the existing weekly-reminder assertion
and a shared Xcode cache failure; the isolated compile resolved only the cache
failure. The data-less QA branch passed 66/66 hosted SQL contracts at 183
migrations with zero active schedules and was deleted after acceptance. A
completed 2026-09-28 11:32 UTC physical backup and exact one-migration dry run
preceded deployment. Production is at 183 migrations; an authenticated viewer
read returns KatMet's profile and one public Mugshot while omitting the
unlocated optional top-cafe summary. Auth, profile, cafe, visit, and Storage
counts and ID fingerprints matched the predeploy baseline. No TestFlight build
was uploaded or physically accepted.

Backend trust amendment (2026-09-25): forward migration
`20260925200700_fix_account_deletion_ack_retention.sql` uses one timestamp for
local-cleanup acknowledgement and its 30-day retention. Hosted deletion of a
disposable QA account had removed Auth, profile, post and Storage content, but
the final acknowledgement returned HTTP 503 because separate microsecond
timestamps violated the check constraint. The focused hermetic check, complete
hosted deletion journey with repeated acknowledgement, and 66/66 hosted SQL
contracts passed at 182 migrations on data-less branches with zero active
schedules. A completed 2026-09-25 11:43 UTC physical backup and exact dry run
preceded production deployment. Auth/profile/cafe/visit/Storage counts and
whole-row fingerprints were unchanged. Both paid QA branches were deleted.
The affected publication account has one post with linked media and authorized
friend access after the prior cafe repair. The owner believes it was the
protected Retry; telemetry provenance remains unavailable. The backend gate is
accepted with that limitation, separate from iPhone acceptance.

Cafe publication recovery amendment (2026-09-24): repository migration
`20260924153000_repair_cafe_insert_returning.sql` repairs the private admission
ordering required by PostgREST cafe `INSERT ... RETURNING`. Production logs and
PostHog identify this as the cause of repeated build-8 publication failures for
an active tester; the failed transactions created no visit or Storage object.
The focused hermetic contract and all 66 hosted SQL contracts pass while
preserving cross-account catalog privacy. A completed physical backup preceded
the release. The pinned dry run contained only this migration; production and
the repository are aligned at 181 migrations. Protected fingerprints, visit and
Storage counts, and bucket visibility were unchanged. A rolled-back production
check using the affected account context passed and left no fixture. The paid QA
branch was deleted after acceptance.

People discovery amendment (2026-09-17): migration
`20260917185300_people_discovery_v1.sql`, follow-up index migration
`20260917204208_people_discovery_foreign_key_indexes.sql`, and Edge Functions
`match-selected-contacts-v1` / `friend-invite` are production-configured. The
repository and production histories are aligned at 179 migrations, and the
pinned dry run reports no pending migration. A new random
32-byte-or-stronger `PEOPLE_DISCOVERY_HMAC_KEY_V1` is configured together with
the first-party route values; `PEOPLE_DISCOVERY_ENABLED` is exactly `true`.
Both functions are active at version 3 with import maps, and the four database
capabilities are enabled after gated acceptance. Keep
`PEOPLE_DISCOVERY_HMAC_KEY_V1` private, set
`PEOPLE_DISCOVERY_ENABLED=true`, and provide first-party
`MUGSHOT_MARKETING_URL` / `MUGSHOT_APP_STORE_URL` values only through Edge
secrets. Contact matching fails closed unless the kill switch is exactly
`true`; missing, differently cased, or malformed values stay disabled. The
migration created all four new capabilities disabled. The completed rollout
deployed the migrations before either function, verified the capability RPC
remained off, validated both functions, and only then enabled the individually
accepted capabilities in `private.discovery_capabilities`. Future changes must
exercise opted-in/opted-out/blocked/cross-account matching and invite
expiry/revocation before client promotion. Disable
`private.discovery_capabilities` individually or set
the Edge kill switch false for rollback; never drop private tables or invalidate
existing friendships. Do not reuse the lookup HMAC key as an invitation key—the
database creates and retains its own versioned invitation key material.
The hosted contract verifies every private-table grant with an unambiguous
`candidate_table` loop before production rollout.
`qa/pglite/check-people-discovery-remote.mjs` then exercises real disposable
Auth and Edge transport and restores all four capability rows to disabled.
The 2026-09-17 rollout passed 66/66 hosted SQL contracts and the complete hosted
harness; today's physical backup completed before deployment, protected
fingerprints and bucket visibility remained unchanged, and the paid QA branch
was deleted after acceptance.

Home/Recipes amendment (2026-09-16): additive migrations
`20260915212702_home_recipe_workspace.sql` through
`20260916020417_home_recipe_http_conflicts.sql` are production-deployed. They
introduce owner-bound workspace synchronization,
private version content, nested projection allowlists, attribution preservation,
owner export v4, private attempt-media paths, and immediate HTTP 409 conflicts.
They do not backfill ambiguous legacy measurements, make a bucket public, or widen
Storage access.

The owner-approved data-free `home-recipes-acceptance` branch aligned all 177
repository migrations with schedules disabled. All 65 SQL contracts, the real
Home Auth/API/Storage harness, and native hosted transport passed. The synthetic
branch was then deleted and its absence verified. A fresh production physical
backup completed before deployment. The pinned dry run contained only the two
reviewed migrations; production advanced from 175 to 177 migrations with content
fingerprints, counts, Storage inventory, and bucket visibility unchanged. New
private tables began empty with RLS enabled, and the native flag now defaults on
with an explicit stored-off rollback. See the
[current evidence and rollout state](HOME_RECIPES_IMPLEMENTATION.md).

Current amendment (2026-09-14): production is at 170 migrations with local shared-text
validation and reactive human moderation. OpenAI execution, schedule and server
secrets are retired. See [current repair status](REPAIR_SHARING_STATUS.md) for
preservation evidence and long-press profile controls. Earlier OpenAI rollout notes
below are historical and superseded by this amendment.


# Mugshot Supabase release workflow

> Current repair: [Repair and sharing status](REPAIR_SHARING_STATUS.md) supersedes
> the earlier delivery and acceptance statements below for moderation, Friends
> publication, profile sharing and the reported native bugs. Those earlier
> checkpoints remain evidence of the previous candidate, not this repair's acceptance.

## Current repair deployment — 2026-09-14

The repair is now production-configured at 168 migrations with all five matching
functions deployed. Original-table fingerprints and bucket visibility passed
preservation checks. The dev candidate is installed on the owner's iPhone and
the recorded phone checks passed. Technical-backlog recovery completed with 69
approvals and one explained missing-photo service item; see [the current repair status](REPAIR_SHARING_STATUS.md) for exact outcomes.
All disposable QA branches are deleted. TestFlight distribution remains held.
The owner-approved historical Friends restoration is deployed; Amanda's previously
excluded Matcha now appears in the anonymous profile response. Opt-outs, hides
and Private exclusion remain enforced.

The older checkpoints below are historical evidence and do not describe the
current production head or active QA resources.


Date established: 2026-07-22

## Outcome

The repository migration directory is the source of truth for MugShot's backend.
A live project is a deployed environment, not a place to make unrecorded schema
changes. Every backend release must prove the same migration history in a
disposable data-less branch, preserve live data with measured evidence, and end
with local/QA/live histories at the same head.

The repository migration head is
`20260913212833_sprint1_saved_cafe_data_api_access.sql`. Sprint 1 migrations
are not deployed to production; follow [Sprint 1 delivery](SPRINT_1_TRACKER.md) for activation
and acceptance gates. Read-only inventory on 2026-09-13 found 127 production
migrations, most recently `20260826143102_profile_editorial_atlas.sql`.
`20260825030917_post_reactions.sql` and the new Sprint 1 migrations are absent
from production. At the initial inventory only the default branch existed. The approved
`sprint1-catalog-qa-20260913` branch was deleted after its database and server
runtime checks; a fresh branch inventory confirms only main remains. The live project reference is recorded in the existing Supabase link,
and QA scripts refuse that production reference.

The first Sprint 1 QA branch was created without data, used for repository
replay and remote contracts, then deleted on 2026-09-13. Automatic replay
exposed damaged stored statements in 85 historical production migration
records. Exact comparison found 84 incorrect records and one legitimate source
record. The 84 incorrect statement arrays have now been repaired in production
with verified schema/row invariants and a rehearsed rollback. See the
[exact repair evidence](SPRINT_1_MIGRATION_HISTORY_REPAIR_2026-09-13.md).
A fresh data-less branch automatically replayed 113 migrations through
`20260809144548`; the next migration requires operational scheduler Vault
configuration. The check branch was deleted and absence verified. The later catalog QA branch replayed all 162 migrations. All 61 contracts
at migration 160 passed together. Focused legacy reflection, comment and recipe
identity admission acceptance also passes at migration 162; the combined
62-contract run passed 61, with the older reflection test expecting edited text
to bypass screening. Its fixtures now explicitly approve those new revisions,
and the focused reflection contract passes with its audience assertions intact.
The complete suite was not repeated after that test-only correction. Native
runtime acceptance remains separate.
See [the dated QA checkpoint](SPRINT_1_QA_2026-09-13.md).

Current staging status: the owner requested real-account production testing
before any TestFlight distribution. The [September 14 staged rollout](#staged-production-owner-test--september-14)
supersedes earlier production-hold checkpoints below. Final bucket privatization
remains held for compatible-client adoption.

## Preservation-first compatibility transition — September 13

Production rollout is held at the owner's explicit preservation requirement.
The distributed `b498d92` client returns historical public photo URLs directly;
it cannot read those URLs after the two legacy buckets become private.
Production read-only inventory found 116 objects across `profile-media` and
`visit-photos`. Counts are objects, not a count of posts or lost records.

A separate branch, `codex/media-compatibility-bridge`, starts at that distributed
source and contains only media resolver/rendering/cache changes. It adds no
Supabase migration, moderation gate, audience change, content rewrite or data
copy. Its signed Simulator build renders legacy profile and visit photos against
the rehearsed cutover. It is not TestFlight accepted. Do not deploy the full
Sprint client first merely because
the media bridge compiles: the full client also expects new server contracts.

Required sequence:

1. Validate the bridge against the current backend contract and against the
   protected-media QA contract. Cover older profile/visit URLs, newer Private
   references, avatars/banners, photo sharing, account switches and relaunch.
2. Distribute compatible native readers only after the separate TestFlight
   authorization. Verify adoption/retirement of incompatible builds before
   the private-bucket cutover. An old anonymous public-object request cannot
   convey the identity needed to authorize Friends or Private media. There is
   no safe universal server redirect that retrofits that identity.
3. Capture a fresh physical database recovery point and a separate recoverable
   Storage-byte backup. A database backup does not back up stored image bytes.
   Prove restoration in isolation; inventory counts alone are insufficient.
4. Capture the read-only content baseline immediately before the change.
   `scripts/check-content-preservation.mjs snapshot receipt.json` requires
   `MUGSHOT_PRESERVATION_DATABASE_URL` explicitly; `verify receipt.json` compares
   original column values and counts, including ownership and audiences, across
   public tables, Auth users/identities and Storage object metadata. Use a
   restricted ignored receipt path. It runs in a read-only repeatable-read
   transaction, never exports rows and refuses to overwrite a baseline.
   It does not replace byte checks or audience/access tests. Concurrent genuine
   writes cause a mismatch requiring investigation, never automatic repair.
5. Rehearse a transition with representative synthetic historical Private,
   Friends and Everyone posts. In addition to row/byte preservation, compare
   actual owner, friend, blocked, stranger and anonymous access before/after.
   Migration `20260914023251` preserves only the exact already-shared revision
   captured at activation. Pending/needs-review remains the real job state;
   no provider approval is fabricated. Edits, rejection, approval and withdrawal
   expire the one-time visibility receipt. New posts receive no receipt.
   Audience, blocking and enforcement checks still apply; Private content is
   excluded. Apply all initial Sprint migrations and receipt capture in ONE
   database transaction so intermediate screening gates cannot hide old posts.
   The isolated replay rehearsed that transaction successfully. Do not use a
   sequence of separately committed migrations for initial activation.
6. Deploy reviewed backend and compatible web readers in the coordinated window
   only after the preceding gates. Verify unchanged original data, byte hashes
   and expected viewer access. Keep writes/activation held if any unexplained
   mismatch occurs. Never reset live, rewrite old URLs, move/delete originals
   or restore public access as an automatic fallback.

Evidence: the preservation guard passed unchanged-data and deliberately
incorrect-fingerprint checks on isolated QA (72 tables). A production baseline
was captured through the read-only MCP connection at
`.codex/production-content-preservation-baseline.json`; the CLI's direct main
branch password was not usable. All 63 hosted SQL contracts now pass after
the reflection contract was restricted to its reserved synthetic fixture IDs.
Production migration head, bucket settings and user content were not changed.

## Non-negotiable invariants

- Never reset, seed, or run behavioral SQL contracts against the linked live
  project.
- Never delete, rewrite, or manufacture existing Joe, Amanda, or other pre-alpha
  content to make a test pass.
- Never edit an applied migration. Repair behavior with a new forward migration.
  If historical metadata must be reconciled, record the exact old/new statement
  hashes and first prove that the metadata repair changes no schema or user row.
- Pin the Supabase CLI version. The current release harness uses `2.109.1`.
- Database migrations land before the client assumes a capability and before an
  Edge Function calls the new RPC.
- External integrations fail closed. Missing APNs, OAuth, scheduler, or signed
  client evidence must disable initiation, not silently emulate success.
- A clean migration replay proves schema reproducibility; it is not a substitute
  for a periodic physical-backup restore drill.

## Routine local verification

Use the no-Simulator-first pyramid:

```bash
./scripts/verify-no-simulator.sh fast
./scripts/verify-no-simulator.sh backend
./scripts/verify-no-simulator.sh full-static
```

These commands never connect to Supabase. `full-static` compiles against the
generic iOS Simulator SDK without booting, installing, or launching Simulator.

## Backend release sequence

1. **Freeze scope.** Review the changed migrations, RPC grants, RLS policies,
   storage policies, Edge Functions, client decoders, and capability gates as one
   contract.
2. **Inventory live read-only.** Record project identity, migration head, table
   counts, deterministic row fingerprints, Storage object count, active Edge
   versions, capability response, backup status, and advisors.
3. **Create a data-less QA branch.** Never copy pre-alpha rows into the destructive
   contract environment. Record the branch ID and hourly cost.
4. **Account for history differences.** Record and review every local-only and
   remote-only migration. Unexplained drift blocks release; an explicitly
   accepted hosted superset must not be deleted or silently replaced. A reset
   of the disposable branch must rebuild the reviewed production history and
   the exact proposed forward changes.
5. **Run the complete remote suite.** Install pinned QA dependencies once, then:

   ```bash
   ./scripts/verify-supabase-qa.sh <qa-branch-id>
   ```

   The runner refuses the production project, seeds only `.invalid` fixture
   identities, and executes every SQL file under `supabase/tests`. TLS is
   encrypted; set `MUGSHOT_QA_SSL_CA_PATH` to a trusted CA bundle when strict CA
   verification is required.
6. **Take the live safety snapshot.** Wait for a completed physical backup. Record
   counts and deterministic whole-row fingerprints immediately before deploy.
   For a destructive or high-volume migration, also complete a separate restore
   rehearsal before proceeding.
7. **Dry-run the exact live target.** Confirm the target project identity and that
   the dry run contains only the reviewed forward migrations:

   ```bash
   npx --yes supabase@2.109.1 db push --linked --dry-run
   ```

8. **Deploy database, then workers.** Apply the reviewed migrations once. Deploy
   pinned Edge Function sources only after their RPCs exist. Never place service
   credentials in migration SQL or source control.
9. **Verify live without test mutations.** Require zero unexplained migration
   drift; compare post-deploy counts/fingerprints; call the public capability RPC; inspect the
   scheduler, function versions, health logs, and security/performance advisors.
   Validate cleanup functions in a rolled-back transaction when possible.
10. **Close the environment.** Delete the paid QA branch and confirm it no longer
    appears. Record what is live, what remains gated, and the exact evidence.

## Capability and compatibility contract

The client calls `get_backend_capabilities_v1()` before enabling backend-dependent
surfaces. A missing or malformed response is a compatibility failure, not an
empty-data state. Additive capabilities may be introduced in a forward migration;
breaking payload changes require a new RPC/contract version and a client overlap
window.

Do not use capability flags to conceal an unsafe partially deployed feature. The
server must still enforce every permission and lifecycle rule independently of
the client UI.

## Current external gates

- **APNs:** worker version 6, the team-scoped key, both topics, badge-aware v3
  contracts, a dedicated cron credential, and exactly one Vault-backed minute
  schedule are live. Real sandbox and TestFlight delivery/tap acceptance
  remains.
- **Home Workbench:** the three repository migrations dated 2026-08-23/24 are
  live and were covered by the 2026-08-24 protected-data fingerprint closure.
- **Expressive post reactions:** the additive column/RPC/activity contract is
  implemented and hermetically verified. Disposable replay, complete remote
  contracts, live impact inventory, deployment, and read-only post-deploy
  verification remain. Historical `visit_reactions` rows are not a backfill
  source.
- **TestFlight:** client upload and tester assignment remain manual gates after
  Simulator and connected-device acceptance.
- **Auth and destructive flows:** provider, password-defense, and account-
  deletion state must be re-inventoried before a release that changes those
  surfaces; historical audits are evidence, not a substitute for current checks.

## Drift response

If local and live migration histories differ, stop. Do not run `db pull`, edit an
applied file, or mark an arbitrary version repaired until the live statements,
local file, and data impact are understood. Prefer fetching missing historical
migrations exactly, or add a forward compatibility migration. Resume deployment
only after a disposable clean reset and the complete contract suite pass.

If post-deploy counts or fingerprints differ unexpectedly, stop feature rollout,
preserve logs/backups, and identify the exact table and migration. Roll forward
with a reviewed repair; do not reset live or reseed user data.

## Protected-media rollout gate (Sprint 1)

Migration `20260913061308_sprint1_protected_media_reads.sql` changes
`profile-media` and `visit-photos` to private and preserves the private visit
bucket. Historical public URL strings remain stored identifiers, requiring
compatible resolvers in every supported native/web recipient path. Do not apply
this migration to production until that compatibility and the full migration
history pass isolated QA. Existing public downloads/cached copies cannot be
recalled. Read-time signatures last 60 seconds; do not imply instant revocation
of an already issued capability.

The migration adds a caller-bound Storage rule covering current screened
profile/visit references, blocks, Private exclusion, and owner recovery. A
restrictive policy overrides older permissive reads; other buckets retain their
existing policies. Local actual-RLS tests pass. Shared-link server signing also
checks projected author/visit/bucket provenance because privileged signing
bypasses Storage RLS. Full remote service integration remains an acceptance gate.

## Analytics erasure deployment gate

The current migration head adds the service-only account analytics queue.
Deploy it before the updated deletion worker. Keep PostHog erasure disabled
until the scoped credential and disposable-account acceptance are verified;
see [analytics plan](POSTHOG_ANALYTICS_PLAN.md). Pending/attention processor
records intentionally retain the minimum retry identifiers after account
removal. Do not purge them as ordinary completed deletion receipts.

## Shared cafe text deployment

The current head includes displayed cafe names, addresses, city/country and
website URLs in eligible shared-content snapshots. Applying it rebuilds affected
queue snapshots and holds changed revisions for screening without calling an
external provider. Server catalog text corrections invalidate affected visits,
profile favorites, list items and recommendations in the same transaction;
measure fanout on QA before production maintenance. Private-only visits/lists
remain excluded. Direct catalog admission/provenance and its raw read surfaces
remain an open gate; this migration does not certify those surfaces.

The subsequent displayed-visit-text migration includes shared `city_state` and
custom rating/category names in visit screening. It excludes numeric values and
unexpected nested properties and rebuilds only eligible shared visit snapshots.
No private brew fields are added. Existing changed payloads return to pending;
apply and measure this backfill in QA before activation.


## Cafe catalog admission deployment

Deploy `verify-cafe` with JWT verification enabled after migration
`20260913191001`. Configure `APPLE_MAPS_PRIVATE_KEY`, `APPLE_MAPS_KEY_ID`, and
`APPLE_MAPS_TEAM_ID` from restricted server secret storage, and retain the
existing `GOOGLE_PLACES_API_KEY`. Never place these values in client build
settings, logs, PR text or tracked files. Generate five-minute Maps authorization
JWTs with only `server_api` scope.

The endpoint validates the Auth user and live Mugshot account, enforces an
atomic 30-attempt/hour limit and admits only server-fetched fields through a
service-only RPC. Provider errors preserve the unsaved state and use a retry
message; do not fall back to marking caller fields verified. Coordinate native
and PWA activation with this endpoint. Existing unverified cafes are retained
and readable only through their authorized content contexts; there is no bulk
approval or private-content screening step.


The production dashboard showed an available physical backup dated
2026-09-13 12:35:29 UTC. This confirms a restore point exists, not a completed
restore drill, and does not cover Storage object bytes. The rollout must not
delete existing Storage objects.


## Deletion scheduler credential

Set a random server-only `ACCOUNT_DELETION_WORKER_SECRET` and store the same
value in the existing `mugshot_account_deletion_service_role` Vault slot used
by the scheduler. The historical slot name does not require a database service
key. The endpoint uses that dedicated bearer when configured; legacy deployments
retain their service-role fallback. Keep the value out of logs and client builds.
Confirm an actual scheduled HTTP 200 before setting the production scheduled
capability flag. QA scheduled execution initially returned 401 with the legacy
key despite successful interactive Auth deletion; a cron success status alone
only proves that the HTTP request was enqueued.


`delete-account` is explicitly deployed with gateway JWT verification disabled:
its user actions validate the token through Auth, while recovery capabilities
and the dedicated worker bearer must also function without a user JWT. This
matches the handler's existing authentication design. The live QA worker now
returns HTTP 200 with its configured secret and 401 with an unrelated bearer.


## Provider staging and paid QA closure — September 13

The production OpenAI key and three Apple Maps settings are stored in Supabase
secrets. Their digests match the approved local credentials. Both
`SCREENING_ENABLED` and `SCREENING_NO_TRAINING_VERIFIED` are explicitly false,
verified by digest, so this is credential staging only. Activation still requires
fresh no-training settings verification, disclosures and accepted runtime gates.
No production migration or new function was deployed at this checkpoint.

The catalog QA branch was deleted and absence verified; only main remains.
Provider deletion polling does not require a paid QA database. A new QA
environment may be created only for active acceptance, then must be removed.


## Native QA closure — September 13

A subsequent data-less native QA branch replayed all 162 migrations and passed
all 62 contracts together. This supersedes the earlier combined-run limitation.
Native sign-in, session restoration and profile setup passed against it. The
new profile was screened in one attempt; its readable route and default absent
Friends-profile consent were verified through live endpoints. The branch was
deleted after the Mac locked again; a fresh inventory contains only main.
Production remains at its original migration head with screening disabled.


### Journey QA permission contract — September 13

The native Saved request exposed a missing explicit grant on
`public.user_cafe_states` in a clean replay. The new migration grants authenticated
SELECT/INSERT/UPDATE/DELETE with owner-only RLS and explicit UPDATE WITH CHECK;
anonymous access remains revoked. Cafe-reference admission is unchanged. Both
the focused Saved owner/isolation test and cafe admission regression passed on
isolated QA, followed by native saving and Favorites display. All 163 migrations
were present on that branch before deletion; only main remains after cleanup.
No new production migration is claimed.

## September 14 preservation verification

The bridge allows historical public profile/visit URLs only when the server
returns the exact missing `can_read_protected_media_v1` API response
(`PGRST202`). Authorization denials, other server errors and network errors
never enable this fallback. Durable Private references always require signing.
The protected backend checks the viewer before issuing a 60-second URL.

Read-only production checks found all 72 original-table fingerprints unchanged.
The encrypted local Storage backup covers 331 objects / 439,219,602 bytes;
every object was read back, decrypted in isolation and compared byte-for-byte.
Keep both the ignored encrypted directory and its separate key. This proves
Storage-byte recoverability, not a physical database restore drill.

The current-contract QA replica included production's nullable `users.website_url`
column, which exists outside its recorded 127 migrations. Both current and
protected QA passed 30 photo/audience cases plus profile authorization checks.
The same access matrix passed after atomic cutover with all eight pre-existing
shared jobs still pending. No synthetic approval was used for that transition.
The fresh protected fixture matrix separately uses synthetic approvals only.

The cutover fingerprint guard intentionally stopped on `activity_events`:
migration `20260913042008` replaces notification copy and removes `list_title`
metadata. All other 71 original tables matched, including posts, owners,
audiences, Auth identities and Storage metadata. This is NOT an unexplained
post loss and NOT a full 72-table cutover pass. Production activation remains
held until that notification-copy transformation is explicitly reconciled with
the preservation requirement and the database recovery gate is satisfied.
No production migration or bucket change occurred during this verification.

## Staged production owner test — September 14

The owner clarified rollout scope: install the new dev build against real
production data for personal validation; keep TestFlight and App Store review
on hold. The production database now has all 164 migrations and ten updated
Sprint functions. Original bucket visibility is deliberately retained during
this stage; this is not completion of legacy public-photo protection.

`scripts/build-preserving-sprint1-rollout.mjs` generates the exact reviewed
37-migration SQL bundle from the 127-migration source head. It never connects to
a database itself. The artifact runs a single transaction, locks original tables
against concurrent writes, fingerprints every original column, captures existing
notification copy and bucket visibility, applies the migrations and their original
history statements, restores notification copy/visibility, and aborts the entire
transaction if any original table differs. Locks have a five-second timeout.
Never replay the generated artifact after the source head has advanced.

An isolated hosted rehearsal proved all 72 original tables unchanged and passed
30 photo/audience checks plus profile checks, with eight historical jobs honestly
pending. The identical production artifact committed with 72/72 preservation
checks passing. Original notification titles/bodies/list metadata were retained;
future notification generation follows the new generic-copy implementation.
Do not later replace historical notification copy without a separate decision.

Before deployment, encrypted database data was restored into isolated PostgreSQL:
72 tables, 6,036 rows, original column types and every row fingerprint matched.
This is a logical data-recovery proof, not a physical backup or a full schema/
RLS/index restoration. The previously verified provider physical backup remains
additional recovery evidence. Production Edge Function source was also downloaded
into the ignored backup folder. Keep these backups and their separate keys.

OpenAI feedback/evaluation/input-output sharing was freshly verified Disabled.
The deployed privacy disclosure explicitly describes screening and no training.
Screening and its schedule are enabled; live jobs have begun receiving approval.
Private visits are excluded. The creator account `joe` has founder-review access.
Dedicated production worker secrets are stored server-side and in Vault; the
actual scheduled deletion response returned HTTP 200 before its scheduled flag
was enabled. PostHog erasure stays disabled pending its prior verification;
Apple revocation remains an accepted unverified boundary.

Marketing PR 18 and PWA PR 13 passed checks, were merged, and local main branches
were synchronized. Live privacy, readable-profile and PWA routes return HTTP 200.
The production iPhone dev build installed and launched; Device Hub showed real
feed photos. Analytics is disabled for this dev build. No TestFlight action.
All disposable QA branches were deleted and only production remained in inventory.
