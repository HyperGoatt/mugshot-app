# Place import account ownership — ECC evidence

This focused audit derives its journeys from the current TestFlight-readiness
audit. It targets actual `PendingPlaceImportCoordinator` execution, with local
dependency doubles and deterministic suspended transport. It performs no backend,
phone, production-analytics or TestFlight actions.

## RED — November 30, 2026

- Baseline source: `ad321bb5694da39660e6a88b5e324552637bc45d`.
- Command: `bash qa/place-import-ownership/run.sh`.
- The harness compiles the unchanged production coordinator. Its tiny Supabase
  module supplies only `PostgrestError`/Combine; all network services and state
  stores are isolated fixtures. No SDK credentials or app-group defaults load.
- Account A begins importing a cafe. The cafe-state transport suspends. The
  fixture switches its presented local state to account B, then completes A's
  response. The production coordinator inserts A's cafe into B's local state.
- Actual output: `FAIL: late account-A response inserted ["Owner A Cafe"] into account B`.
- Exit status: **1**, after successful compilation and execution. This is a
  behavior failure, not a tooling or syntax failure.
- RED checkpoint: `2976d23` on `codex/testflight-readiness-audit`.

The initial standalone test establishes the late-result defect. It does not
establish production backend behavior or actual durable queue correctness; native
regressions and the minimal fix will extend those boundaries.

## GREEN

- The coordinator observes local account changes and fences every import with
  its exact owner activation. An A-to-B-to-A round trip creates a new activation.
  Stale results cannot write cafe state, show completion/recovery, trigger another
  remote stage or acknowledge the queue.
- Authenticated transport freezes the verified owner's bearer for the existing
  cafe, interaction and list contracts; it cannot adapt an in-flight import to
  the shared client's next account. This changes no server schema or grants.
- New owner drain requests remain pending while an earlier request finishes.
  Interrupted guest commands freeze their first authenticated owner durably;
  unsigned guest imports retain their local-only behavior.
- Current-recovery and destination checks reject captured dialogs after account
  changes. The queue retains the original command/identity for safe retry; a
  scope change during actor acknowledgement conservatively restores that promise.
- Command: `bash qa/place-import-ownership/run.sh`.
- Actual output: `PASS: late account-A response cannot mutate account B or acknowledge its import`.
- Exit status: **0**. The GREEN runner compiles the actual coordinator, actual
  Cafe/SupabaseCafe/PendingPlaceImport models and actual durable queue, with
  isolated UserDefaults and injected state/network effects. Production transport
  entry points fail immediately if accidentally called by this fixture.

Native target `testMugshotTests/PendingPlaceImportCoordinatorTests` adds the
following regression guarantees using the actual coordinator, DataManager and
queue. **All 13 native cases passed** in the parent audit's coordinated
`MugshotTests` run on its isolated iOS 27 Simulator
`06F691BA-A449-4352-B4AC-0572FD84C755`.

The retained result bundle is
`.codex/testflight-readiness-2026-11-30/combined-regression-red.xcresult`.
The combined batch executed 43 tests: **42 passed, one failed**. Its only failure
was a separately introduced reaction-glyph regression test used as intentional
RED evidence; this is not an overall-green result bundle. The place-import suite
and all 13 individual nodes are explicitly `Passed`. The result was independently
inspected with:

```sh
xcrun xcresulttool get test-results tests --path .codex/testflight-readiness-2026-11-30/combined-regression-red.xcresult
```

| Guarantee | Native scenario |
| --- | --- |
| A stale entry cannot write before networking | Stale A drain presented in B |
| Late A results never populate B or remove A's command | A response suspended across B login |
| Returning to A does not revive its previous activation | A-to-B-to-A late response |
| A new owner's drain is eventually processed | B request during A network wait |
| A guest promise cannot move between authenticated accounts | Durable first-owner claim before network wait |
| Guest capture still works offline | Guest save and local reload without a client |
| Account changes during client creation prevent the first write | Suspended client factory |
| Transport and result identities must match | Wrong session and wrong response owner |
| A stale transport denial does not invent destination failure | Session changes while a denied request is pending |
| Lost responses retain the exact durable retry | Network failure followed by a new coordinator |
| Recovery actions and list choices belong to the active dialog | Foreign list and stale A-to-B-to-A dialog rejection |
| Later remote stages stop after account changes | Interaction wait followed by a B login |
| Cancellation preserves A and does not lose pending B | Cancelled A network wait with a queued B drain |

## Coverage and limits

The retained native coverage report records **197/283 executable lines (69.6%)**
for the coordinator file. The exercised coordination paths include `performDrain`
at **49/53 (92.5%)** and `process` at **41/42 (97.6%)**, with initialization and
several activation/callback fences at 100%. The live SDK transport factory is not
executed by the injected native suite. This is focused coverage, not an app-wide
percentage or proof of every transport branch. The standalone regression does
not establish the live SDK adapter, production RLS, physical hardware, or
TestFlight acceptance. Native compilation/runtime and the
13 focused cases are locally verified; the parent audit's broader repository,
Simulator-journey, physical-device and distribution checks remain separate gates.
