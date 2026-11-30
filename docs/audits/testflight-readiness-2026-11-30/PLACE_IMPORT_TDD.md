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

The initial standalone test establishes the late-result defect. It does not
establish production backend behavior or actual durable queue correctness; native
regressions and the minimal fix will extend those boundaries.

## GREEN

Pending. The reproducer and RED checkpoint precede production behavior changes.
