---
document_type: living
status: current
last_verified: 2027-01-01
---

# Repository map

## Map and Cafe Details

[MapTabView](../testMugshot/Views/Map/MapTabView.swift) owns the visible
region, filters, pin presentation and the Debug area preview.
[MapAreaCafeSearch](../testMugshot/Services/MapAreaCafeSearch.swift)
coordinates Apple cafe and coffee shop searches, merges results and
discards stale responses. The Saved map uses its own selection.

The [shared detail sheet](../testMugshot/Views/Saved/SavedTabView.swift)
owns navigation, private notes and loading. Native controls live in
[CafeDetailComponents](../testMugshot/Views/Saved/CafeDetailComponents.swift)
and [CafeVisitSections](../testMugshot/Views/Saved/CafeVisitSections.swift).
[CafePlaceTarget](../testMugshot/Models/CafePlaceTarget.swift) checks the
storefront for [CafePlacesView](../testMugshot/Views/Saved/CafePlacesView.swift).
[CafeRatingService](../testMugshot/Services/Supabase/CafeRatingService.swift)
computes the viewer-specific score independently of the recent sip list.
[CafePlaceLinkService](../testMugshot/Services/Supabase/CafePlaceLinkService.swift)
checks the active account for the [review functions](../supabase/migrations/20270101184233_cafe_place_links.sql).
[CafePlacePicker](../testMugshot/Views/Saved/CafePlacePicker.swift) owns
manual selection. [CafePlacePilot](../testMugshot/Models/CafePlacePilot.swift)
contains the Debug-only trip and reviewed snapshot.
[CafePlaceMatch](../testMugshot/Models/CafePlaceMatch.swift) owns the
curated inputs, per-viewer choices and automatic ID version and expiry.
[CafeBranchIndex](../testMugshot/Services/CafeBranchIndex.swift) checks
the Apple pin against nearby branches in a local SQLite file. Only a
unique public storefront can start a new automatic search in Debug.
The [offline importer](../scripts/cafe_place_matching/import_overture.py)
builds it from Overture Places. [Settings](../testMugshot/Views/Profile/SettingsView.swift)
displays the licenses when the resource is present.
[CafeTextSearch](../testMugshot/Services/CafeTextSearch.swift)
requires the same ID across address, area and business name searches. See
[local configuration](LOCAL_CONFIG_SETUP.md) for the two iOS keys and
[data ownership](REAL_DATA_FLOW_STATUS.md) for per-viewer choices.
The [ID lookup](../scripts/cafe_place_matching/lookup.py) and
[batch classifier](../scripts/cafe_place_matching/matching.py) run outside
the app. See [review operations](SUPABASE_RELEASE_WORKFLOW.md).

## Task sources and fresh baselines

| Work | GitHub source | Primary checkout |
| --- | --- | --- |
| Native iOS app, widgets, app backend, shared brand authority | `HyperGoatt/mugshot-app` | This repository's everyday checkout |
| Marketing website, landing pages, SEO/GEO, public web routes, product-email integration | `HyperGoatt/mugshot-marketing` | Sibling `mugshot-marketing` directory |

Run `python3 scripts/prepare-task.py --repository app` before an independent app
task, or `--repository both` before website/email work that also consumes the app
brand kit. The helper discovers the primary app checkout from Git worktree
metadata, verifies each expected origin, fetches GitHub and fast-forwards clean
main only. Use its exact printed commit when creating the feature worktree.
It never rewrites a feature branch or claims that an existing worktree became
current just because main was refreshed.

Marketing source and its email operating guidance are separate from app source.
Do not recreate that site inside this repository or use an old app feature branch
as the website baseline. Explicit continuations of held app work retain their
recorded dependency instead of being promoted to main by this helper.

## Brand and character ownership

[Brand authority](brand/README.md) owns reusable identity, imagery, tokens, voice,
and channel references. [Mugsy's identity contract](brand/identity/README.md)
and `identity/mugsy-spec.json` own the frozen reference, native core hashes, pose
definitions, asset names, optical registration, and generation/review receipts.
`scripts/mugsy-catalog.py` generates `Design/MugsyPoseCatalog.swift` and checks
the source contract. `Views/Components/MugsyCatalogView.swift` exposes native and
artwork rendering; `MugsyExpandedAccessoryView.swift` adds props without defining
new anatomy. `Views/Developer/MugsyPoseCatalogSheet.swift` exposes the catalog in
Mugsy Studio. Native reference renders come from actual production SwiftUI source
via `scripts/render-mugsy-catalog.py`, without launching a Simulator.

## Friends Feed and group visits

[FeedTabView](../testMugshot/Views/Feed/FeedTabView.swift) owns scope, search
and post selection. [SipDetailScreen](../testMugshot/Views/Feed/SipDetailScreen.swift)
uses [SipPostDetail](../testMugshot/Views/Feed/SipPostDetail.swift) for both
personal and shared posts. The reading determines which notes and ratings
are visible. [Shared posts](../testMugshot/Views/Feed/SharedPostsView.swift)
uses [ActivityService](../testMugshot/Services/Supabase/ActivityService.swift)
to read and send visit recommendations. Tapping a row opens the existing
Activity visit destination. [Linked orders](LINKED_ORDERS.md) connects
Activity, Feed, the standard Add composer and publication recovery through
a viewer-scoped store. Journal retains the original entries.

## Native Home/Recipes implementation

`Models/HomeRecipeWorkspace.swift`, `Models/HomeWorkbenchModels.swift`,
`Models/SipDraft.swift`, `Services/HomeRecipeWorkspaceStore.swift`,
`Services/Supabase/HomeRecipeWorkspaceService.swift`,
`Views/Add/HomeSipV3SetupView.swift`, `LogASipV3ProductionViews.swift`, and the
remaining `Views/Add/Home*` recipe screens contain the default-on,
production-configured native flow. The development preview uses
`Models/RecipeCollection.swift`, `Services/RecipeCollectionStore.swift`,
`Views/Add/Recipe*.swift` and the shared Log a Sip composer.
`RecipeCollectionTests` and `RecipeLibraryUITests` cover the preview.
Focused coverage lives in `testMugshotTests/HomeRecipeWorkspaceTests.swift`,
`testMugshotTests/HomeRecipeHostedIntegrationTests.swift`,
`testMugshotUITests/HomeRecipesJourneyUITests.swift`, and the `qa/pglite/home-*`
harnesses. [Ownership, acceptance, and rollout state](HOME_RECIPES_IMPLEMENTATION.md).

## Repository and targets

This Desktop checkout is the active source of truth. It contains a SwiftUI iOS
app, unit and UI test targets, widgets, a share extension, Supabase migrations
and Edge Functions, hermetic PostgreSQL behavior tests, scripts, and product or
release evidence.

The app targets iOS 18.5 and pins Supabase Swift 2.54.1 and PostHog iOS 3.68.4
through the committed package resolution. The app, MugshotWidgets and
MugshotShareExtension compile the same `testMugshot/Design/BrandColors.swift`
source. The app and the share extension also share
`Design/MugshotToolbarAction.swift` for text actions in native navigation
bars. The Xcode project controls target membership. The share extension
hosts the local request form. `testMugshot/Recipes` shares the reader,
review UI and protected inbox with the app. `RecipeInboxCoordinator`
commits library selections in the app. `PendingPlaceImportCoordinator`
retains the cafe queue and destination recovery in `MainTabView`.

For [Debug social imports](SOCIAL_IMPORT_PILOT.md), see
`Recipes/SocialShareInput.swift`, `SocialPostReader.swift`, `SocialEvidence.swift`, `SocialVisualEvidence.swift`,
`SocialTicket.swift`, `SocialQueue.swift`, `SocialReviewView.swift` and `SocialMapLookup.swift`.
For the [on-device video test](SOCIAL_IMPORT_PILOT.md#on-device-public-video-test),
the app and extension share `Recipes/SocialDeviceReader.swift`,
`SocialPublicPost.swift`, `SocialPostHTTP.swift` and `Services/SocialMovieReader.swift`.
The app owns `Services/SocialImportCenter.swift`, `SocialDelivery.swift`,
`SocialPreviewReader.swift` and `Views/Saved/SocialImportsView.swift`.
The app and extension stage local files through `Recipes/SocialMovieInput.swift`.
`SocialReadingInput.swift`, `SocialReading.swift` and `Services/SocialAnalysisClient.swift`
connect the opt-in pilot to `supabase/functions/read-social-post`. Its
reservation contract runs in `qa/pglite/check-social-read.mjs`. Check
controls live under Developer settings. The local report reader and tests
are in [qa/social-share](../qa/social-share), alongside the optional
foreground Mac reader, Vision and CryptoKit helper and development
pairing utility. The optional public video mode validates one shared link,
its redirect and the source metadata in `shared_video.py`. Its checks are
in `test_shared_video.py`.

## App entry and shell

- `testMugshotApp.swift` configures analytics, local storage, system delegates,
  UI-test fixtures, and `MugshotRootView`.
- `MugshotRootView` owns auth callback intake, first-launch onboarding, session
  restore, profile completion, and transition into the app shell.
- `MainTabView` owns Map, Feed, composer, Saved, and Journal/Profile plus global
  sheets, routers, recovery coordinators, Activity, share/import commands, and
  scene lifecycle reconciliation.

## Product domains

| Domain | Primary responsibility |
| --- | --- |
| Auth/Profile | Identity, callbacks, session/account isolation and public profile projections |
| Composer/Visits | Cafe, Home, and Elsewhere capture; Home setup/guidance/reflection/private save; drafts, uploads, publication, edit/delete, and recovery |
| Home and Recipes | Preparation library across coffee/matcha/tea/components/drinks, recipes, frozen targets, optional actuals, reusable sessions, history, and owner journal projection |
| Feed/Social | Viewer-scoped feed/detail, the People discovery hub, selected-contact matching, profile/invite sharing, suggestions, friends, expressive reactions over legacy-compatible likes, threaded comments, mentions, historical coffee reactions, and tags |
| Map/Saved | Search, cafe identity, saved state, discovery and collaborative lists |
| Journal/Taste | Canonical history, reflections, Taste Passport and sensory projections |
| Safety/Ownership | Visibility, blocks, reports, enforcement, export, deletion and public links |
| Activity/Notifications | Activity events, preferences, device ownership, APNs delivery and deep links |
| System entry points | Widgets, share extension, universal links, local nearby reminders and pending commands |

## Data layers

`DataManager` remains the account-scoped local bridge for guest state, fallback
presentation, settings, fixtures, and recovery. Supabase services own signed-in
remote operations and enforce exact account checks before and after async work.
Viewer-specific RPC projections prevent raw-table access from becoming a privacy
shortcut.

See [Real data flow status](REAL_DATA_FLOW_STATUS.md) for the authority matrix.

## Backend

- `supabase/migrations/` is the forward-only schema source of truth.
- `supabase/functions/` contains pinned Deno Edge Functions for analysis,
  account deletion, Activity delivery, public sharing, selected-contact matching,
  and minimal noindex invitation landing pages.
- `supabase/one-off/` preserves source for completed temporary operations; the
  National Coffee Day sender is archived there and is not deployed.
- `supabase/tests/` contains SQL security and behavior contracts.
- `qa/pglite/` provides hermetic migration and lifecycle checks without a live
  Supabase connection.
- `qa/pglite/check-post-reactions.mjs` exercises the additive reaction RPC,
  visibility/blocking, concurrency, legacy defaults, and Activity lifecycle.
- `scripts/verify-supabase-qa.sh` targets only a disposable QA branch and refuses
  production.

## Notification entry points

`NotificationDeviceCoordinator` owns shared iOS authorization, capability
gating, typed environment selection, and device reconciliation;
`ActivityNotificationInterfaces` provides injectable authorization,
UIApplication, device-service, client-factory, badge, and account-bound refresh
boundaries; `MugshotNotificationAppDelegate` owns APNs callbacks and
presentation; `ActivityService` and `ActivityCenterStore` own Activity data and
authoritative badge convergence; and
`supabase/functions/deliver-activity` owns APNs transport and the additive
badge payload. V2/v3 device RPCs preserve client compatibility, while the
canonical Vault-backed `pg_cron` job owns one-minute worker invocation. Local
nearby cafe notifications share the authorization coordinator but use a
separate local route envelope.

The main app target keeps Simulator Debug signing automatic. Physical Debug
selects the named `Mugshot Debug Push Development` profile and Apple
Development identity only for `iphoneos`; Release retains its separate manual
App Store profile. Debug widgets and share-extension signing remain automatic.

## Verification

`scripts/verify-no-simulator.sh` provides fast, backend, and full-static modes.
The fast path validates diffs, spelling, documentation, conflicts, and migration
names. Backend adds Deno and hermetic PostgreSQL contracts. Full-static adds a
generic iOS compile without booting Simulator.

Simulator, connected-device, Release, and TestFlight checks are used only when
the risk tier or release gate requires them. See
[Verification policy](VERIFICATION_POLICY.md).
