# Build 8 data compatibility fixtures

Historical audit evidence, 2026-11-30. Current verification authority is
[the verification policy](../../VERIFICATION_POLICY.md); this report supplements
[the runtime matrix](RUNTIME_MATRIX.md). It does not establish an actual
TestFlight upgrade or physical acceptance.

Status: **PENDING native execution**. The parent runner owns compilation and
execution of `BuildEightDataCompatibilityTests`. No new PASS or RED is claimed.
This adds verification of existing persistence behavior; it changes no product,
data ownership, backend, privacy, or distribution contract. Living-document
verification status is maintained by the parent audit.

## Schema provenance

The recorded build 8 source is
`e07cb5f90e5cdf3313893f2947dc31a0135fd6b9`, commit title
`Prepare TestFlight battery patch build 8 (#84)`. Fixtures contain synthetic
identities, safe authored text and locally generated JPEGs. Their JSON is
handwritten from that revision's declarations, raw values and store paths;
today's models never generate the initial fixture bytes. Store writes occur
only after the original old-schema values have been decoded and asserted.

The source comparison used `git show <revision>:<path>` and
`git diff e07cb5f e2414bc -- <path>`. Relevant old-source contracts are:

| Area | Build 8 schema authority | Old representation retained by the fixture |
| --- | --- | --- |
| Journal and Saved | `Services/DataManager.swift`, `Models/AppData.swift`, `User.swift`, `Cafe.swift`, `Visit.swift`, `CafeExperienceModels.swift` | `MugshotUserAppData.v1.<lowercase-owner-uuid>`; numeric dates; private visit and complete private cafe session; original owner, cafe, visit and session IDs; Saved cafe membership |
| Journal media | `Services/PhotoCache.swift` | `VisitPhotos/v2/users/<owner>/<photo-key>.jpg`; the JSON stores the key without `.jpg` |
| Composer draft | `Models/SipDraft.swift` and `Services/SipDraftStore.swift` | `MugshotSipDraft/v2/users/<owner>/<draft>/draft.json`, sibling JPEG, account `active-draft-id`; ISO8601 dates; old private `v3Home...` keys |
| Home workbench phases | `Models/SipDraft.swift:72` | Fixed raw values `workbench`, `brew`, `actuals`, `capture`, `sip`, `recipe`, `publish`; the test deliberately does not enumerate current cases |
| Pending publication | `Services/PendingVisitSubmissionStore.swift`, `Services/Supabase/VisitPhotoUploadService.swift` | Build 8 already uses the version 2 envelope and `MugshotPendingVisitSubmission.v2.<owner>` key; numeric dates; phase integers 1/2; `v2/users/<owner>/<visit>/photo-0.jpg`; stable owner/visit/object UUID Storage path |
| Home workspace | `Models/HomeRecipeWorkspace.swift:1,308,338,378,410`, `Services/HomeRecipeWorkspaceStore.swift` | `MugshotHomeRecipes/users/<owner>/workspace-v1.json`; numeric dates; `.coffee` versions and old method raw values; old custom fields, saved private attempt, draft, publication draft ID, active and finished preparations |
| Home inventory | `Models/HomeWorkbenchModels.swift`, `Services/HomeLibraryStore.swift` | `MugshotHomeLibrary/users/<owner>/library-v1.json`; ISO8601 dates; owner-bound bag, equipment and recent setup; local bag photo and private remote path |

The selected journal models, DataManager, LocalAccountScope, PhotoCache and
HomeLibraryStore are byte-for-byte unchanged between these two revisions.
SipDraftStore changes only add a continuation matching helper; its encoding
and paths remain the same. The outbox adds optional
`completedPhotoObjectPaths`. The old draft fixture omits the new Home path,
next-time note, actuals and launch-context fields. The workspace fixture omits
new method names, stable custom-field keys, manual rating, rating criteria,
sensory snapshot, custom actuals, publication status and preparation phase
fields. Assertions cover their intended current defaults while preserving
the original persisted values.

## Native guarantees awaiting execution

Source: [BuildEightDataCompatibilityTests.swift](../../../testMugshotTests/BuildEightDataCompatibilityTests.swift).
Six methods produce twelve invocations because the old-phase method has seven
fixed arguments.

| Test | Guarantee | Result |
| --- | --- | --- |
| `scopedJournalPreservesPrivateVisitSessionAndPhotoAfterReload` | A scoped build 8 journal keeps private note/audience, Saved membership, IDs, session relationship and photo bytes through a current write and new store instance; guest and a second account cannot read its records/media | PENDING |
| `scopedHomeDraftDecodesEveryBuildEightPhaseAndKeepsItsPrivateMedia(phase:)` | All seven old phase values restore exactly; Home bag/baseline relationship and private note/audience survive current write/reload; new fields use safe defaults; a copied owner-A bundle in owner-B's directory is rejected | PENDING, 7 arguments |
| `scopedV2OutboxPreservesAmbiguityFinalizationAndIndependentRetryReceipts` | Original FIFO IDs, stable media plan, ambiguous finalization and finalized receipt remain; old missing upload acknowledgements default nil; current retry acknowledgement and independent tag/attachment receipts survive stale saves and process reload; published media cannot be discarded | PENDING |
| `foreignOwnerV2OutboxIsRejectedWithoutRewritingItsBuildEightBytes` | Copying a build 8 owner-A envelope under owner-B's key fails closed and preserves the original recovery bytes | PENDING |
| `coffeeWorkspacePreservesOldVersionsSessionsAndPrivateAttemptsAcrossRewrite` | Old `.coffee` versions, custom field, recipe IDs, numeric dates, private reflection/media, publication draft, inferred preparation phases and ready time survive a current private-note edit and reload; absent new fields default safely; other account/guest sees no records | PENDING |
| `homeLibraryKeepsBuildEightISO8601InventoryEquipmentAndPhotoOwnership` | Old inventory/equipment/recent snapshot values and private photo references load unchanged through a new store instance; other-account/guest inventory and other-account media stay empty | PENDING |

The pending native selector is
`testMugshotTests/BuildEightDataCompatibilityTests`. These are local fixtures;
they neither authenticate nor synchronize any backend. All defaults and media
are confined to temporary test resources with cleanup. The Home workspace
store receives no-op completion/removal recorders and no sync operation runs.

## Evidence boundary

Previously passing `AccountScopedLocalStateTests`, `PendingVisitOutboxTests`,
`HomeWorkbenchTests` and `HomeRecipeWorkspaceTests` cover valuable generic
legacy migrations and default decoding. Several write current model JSON
under older keys, and the named draft/outbox migration cases use unscoped/v1
formats older than build 8. The new cases add exact older source shapes and
already-scoped file/key layouts instead of treating those generic passes as
proof of build 8 compatibility.

Even a native PASS establishes compatibility of these bounded source-derived
fixtures only. They are not a captured personal container or extracted bytes
from the distributed executable. A genuine in-place TestFlight upgrade,
Keychain/session restoration, extension app-group access, signing behavior,
notification permissions and physical media access remain separate acceptance.
No claim is made about downgrading current data back to build 8, arbitrary
corruption, every possible historical content combination or server migration.
