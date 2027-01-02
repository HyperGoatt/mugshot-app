---
document_type: living
status: current
last_verified: 2027-01-01
---

# Local Config Setup

Keep client-safe Supabase configuration and optional Google Places
development settings local when building the native app.

## Files

Tracked:

- `Config/Info.plist`
- `Config/SupabaseConfig.xcconfig`
- `Config/SupabaseConfig.local.xcconfig.example`

Ignored:

- `Config/SupabaseConfig.local.xcconfig`
- `Config/Places.local.xcconfig`
- `Config/CafePilot.local.xcconfig`
- `testMugshot/CafeBranches.local.sqlite`

## Setup

1. Copy the example file:

```text
Config/SupabaseConfig.local.xcconfig.example
```

2. Create:

```text
Config/SupabaseConfig.local.xcconfig
```

3. Fill in client-safe Supabase values:

```text
MUGSHOT_SUPABASE_URL = https:/$()/YOUR_PROJECT_REF.supabase.co
MUGSHOT_SUPABASE_PUBLISHABLE_KEY = sb_publishable_REPLACE_ME
```

The `https:/$()/...` form is intentional. In `.xcconfig` files, plain `https://` can be parsed as `https:` followed by a comment.

## Key Rules

- Use only client-safe Supabase keys in the iOS app.
- Prefer current Supabase publishable keys when available.
- A legacy anon key is still client-side/public, but do not treat it as secret app logic.
- Never use a service-role key.
- Never use an `sb_secret_...` key.
- Never commit `Config/SupabaseConfig.local.xcconfig`.

## How The App Reads Config

`Config/SupabaseConfig.xcconfig` is attached to the app target build configurations.

`Config/Info.plist` contains build-setting placeholders:

```text
MUGSHOT_SUPABASE_URL
MUGSHOT_SUPABASE_PUBLISHABLE_KEY
```

At build time, Xcode expands those placeholders from the ignored local config. At runtime, `SupabaseConfiguration` reads the values from `Bundle.main` or process environment.

## Verification

Safe checks:

- Build succeeds.
- The app opens to the auth screen instead of "Supabase config needed".
- The built app bundle does not contain `SupabaseConfig.local.xcconfig`.
- `Config/SupabaseConfig.local.xcconfig` is ignored by git.

Do not print local key values into logs, docs, screenshots, or final reports.

## Optional Google Places UI Kit

The app target uses GooglePlacesSwift 11.4.1 through Swift Package Manager.
Default builds have no key. To configure a development build, the ignored
`Config/Places.local.xcconfig` can define `MUGSHOT_PLACES_Debug_KEY`.
The app reads the expanded `MUGSHOT_PLACES_UI_KEY` from Info.plist.
A Release build requires its own separately approved configuration.
Keep the release setting empty until production activation is authorized.

Use the **Mugshot** Cloud project (`mugshot-477117`). Restrict the
existing UI Kit key to Places UI Kit and `co.mugshot.app.dev`. For a
live Simulator check, override the default `co.mugshot.app` identifier
with the development identifier and use matching extension identifiers.
Keep the production identifier off development keys. Preserve the existing
development reader flags when updating the owner's phone.

Client keys and pilot data can be recovered from app bundles. Keep local
files, build products and logs private. Never use a server credential in
the app. Remove the local keys and rebuild for native-only behavior.
Revoke a key in Cloud to stop its use by existing builds.

## Automatic cafe matching in development

Automatic Text Search requires **Debug** and **`co.mugshot.app.dev`**.
Keep the existing UI Kit key unchanged. To enable the optional lookup,
use a separate iOS key restricted to **Places API (New)** and that same
development identifier. The app target expands these local settings into
`Config/Info.plist`.

| Ignored file | Debug setting | Runtime key |
| --- | --- | --- |
| `Config/Places.local.xcconfig` | `MUGSHOT_PLACES_Debug_KEY` | `MUGSHOT_PLACES_UI_KEY` |
| `Config/Places.local.xcconfig` | `MUGSHOT_SEARCH_Debug_KEY` | `MUGSHOT_PLACES_SEARCH_KEY` |
| `Config/CafePilot.local.xcconfig` | `MUGSHOT_QUERY_Debug_DATA` | `MUGSHOT_QUERY_DATA` |

The curated list is optional. Set its query data to a single line of
Base64 encoding a UTF-8 JSON array.
Each object supplies a public `name`, full branch `address` including any
suite, city and state, and optional `appleID` and `title` for on-device
matching. Only a unique normalized name or title and branch address can
select a query. A two-part street and city preview needs an explicit
matching Apple storefront ID. The local title never goes to Google. Use
independent public business sources for the name and address. Omit Google
IDs, private pins, coordinates, journal content and visit history.
Base64 provides no secrecy.

An Apple Maps ID and a unique match to a public point in the US index are
required even for a curated query. The directory can supply the first
query only. Without a matching point, the viewer can use the picker.

Full details can issue up to three Text Search (New) requests. Each
uses the field mask `places.id,nextPageToken`. First, send the public name
and address with a page size of two. Only one ID with no additional page
can trigger the two parallel checks. Search for cafes in a 150 m square
and for the business by name, city and state with a 200 m location bias.
Both use the index point and check only the first 20 results. The same
ID must appear in both. No request uses the Nearby Search endpoint.
A successful server response, including a null match, takes precedence
over automatic lookup. See [listing selection and corrections](REAL_DATA_FLOW_STATUS.md).

## US business index for automatic matching

For automatic matching in Debug, include
`testMugshot/CafeBranches.local.sqlite`. The local build 81 input is
about 25.69 MB and contains 245,790 distinct US business records from
[Overture Places 2026-12-16.0](https://docs.overturemaps.org/blog/2026/12/16/release-notes/).
They include cafes, coffee shops, bakeries, tea shops and businesses
with coffee-related names. The index contains no Google matches. It
does not add pins to Map. Missing or unreadable data leaves manual
selection available.

Use Python with `pyarrow` installed and local Parquet files from
`theme=places/type=place` in that release. The [offline importer](../scripts/cafe_place_matching/import_overture.py)
reads only local files. Substitute the paths to the inputs and notices.
Choose a new output path because the importer refuses to overwrite an
existing database.

```sh
python3 scripts/cafe_place_matching/import_overture.py /path/to/places/*.parquet \
  --country US --notices /path/to/notices.json \
  --output testMugshot/CafeBranches.local.sqlite
```

Add `--state SC` for a South Carolina subset. The importer checks each
source for a supported license. It accepts a single usable address and
valid coordinates for businesses marked open or missing a status.
It rejects known closures. Google supplies current hours when available.
Keep source files and inputs outside Git. The generated database is
ignored. Release configuration excludes the resource.

Supply a UTF-8 JSON array of objects with `title` and `body` strings.
Include the release, providers by license and a description of filtering,
normalization and indexing. Review the [Overture attribution table](https://docs.overturemaps.org/attribution/#places)
for each release. Include the complete [CDLA Permissive 2.0 text](https://raw.githubusercontent.com/Community-Data-License-Agreements/Releases/main/CDLA-Permissive-2.0.txt),
[Apache 2.0 text](https://www.apache.org/licenses/LICENSE-2.0.txt)
and [Foursquare OS Places notice](https://opensource.foursquare.com/places-notice-txt/).
Preserve the Foursquare copyright and identify [CC0](https://creativecommons.org/publicdomain/zero/1.0/)
sources. The importer checks the two license texts and attribution
markers. Review the complete notices in **Settings → Cafe data licenses**
when the local resource is present.

## Reviewed snapshot and field trip

The reviewed snapshot introduced in build 79 also uses
`Config/CafePilot.local.xcconfig`. Set `MUGSHOT_PILOT_Debug_LINKS`
to a Unix timestamp followed by
comma-separated `digest:googleID` entries. Use lowercase hex SHA-256 of
the UTF-8 string `apple:<provider ID>` or `cafe:<lowercase UUID>`.
Include only reviewed, unambiguous branches. Never commit local values.
These IDs are recoverable from a development bundle. The snapshot expires in
30 days, rejects conflicting entries and cannot override a server result.
There is no Release lookup in the snapshot.

In Debug, Settings → Cafe field trip opens the sample list. The launch
arguments `--debug-open-live-cafe --cafe-stop=0` open the first public
Apple listing after session restoration. Indices 0 through 5 select stops.
Neither opening the list nor viewing a stop creates a visit or saved cafe.
The screen uses normal cafe actions, so an explicit save or sip is real.
Automated tests and Release do not present this tour on launch.

To check the live area search in Debug, launch with
`--debug-cafe-area=32.65593,-79.94078,0.0042`. The values give the latitude,
longitude and span in degrees for a Folly Beach map. This view starts
on All with the user location hidden. Its filter does not replace the
normal Map preference. Apple returns the area pins. Open full details
to try a match at a place outside the curated list.

## Requests and release checks

The standard [Place Details view](https://developers.google.com/maps/documentation/places/ios-sdk/place-details-ui-kit)
is billed per [component instantiation](https://developers.google.com/maps/documentation/places/ios-sdk/places-ui-kit-overview).
Area searches and compact previews skip the component. Overview and
Reviews use the same Essentials instance, including the address and
opening hours. A retry or reopening the cafe can create another billable
load. Submitting a manual search creates a separate Essentials Place
Search component. Choosing a result can then load a details component.
No Pro component or separate photo request is used. Count automatic
Text Search separately from UI Kit loads. The optional
[batch tool](SUPABASE_RELEASE_WORKFLOW.md) uses its own server credential
and never runs in the app.
Review [current prices](https://developers.google.com/maps/billing-and-pricing/pricing)
and set appropriate project quotas before rollout. UI tests, Xcode previews
and hosted unit tests skip automatic Google loads.

Before release, review Google's [attribution and privacy requirements](https://developers.google.com/maps/documentation/places/ios-sdk/policies),
the public privacy policy, App Store disclosures and SDK notices under
About Mugshot. Confirm the local SQLite file is absent from the Release
bundle. Check storefront accuracy, weekly hours and the Reviews tab
when upgrading the SDK.
