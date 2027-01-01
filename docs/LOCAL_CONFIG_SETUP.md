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

## Automatic cafe matching in development build 80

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

Set the query data to a single line of Base64 encoding a UTF-8 JSON array.
Each object supplies a public `name`, full branch `address` including any
suite, city and state, and optional `appleID` and `title` for on-device
matching. Only a unique normalized name or title and branch address can
select a query. A two-part street and city preview needs an explicit
matching Apple storefront ID. The local title never goes to Google. Use
independent public business sources for the name and address. Omit Google
IDs, private pins, coordinates, journal content and visit history.
Base64 provides no secrecy.

For eligible listings, opening full details can send the independent
name and address in a Text Search POST. The field mask is
`places.id,nextPageToken` and the page size is two. A single ID with
no further page can open an Essentials details component. Otherwise,
the viewer can use the picker. A successful server response, including
a null match, takes precedence over automatic lookup. See
[listing selection and corrections](REAL_DATA_FLOW_STATUS.md).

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

## Requests and release checks

The standard [Place Details view](https://developers.google.com/maps/documentation/places/ios-sdk/place-details-ui-kit)
is billed per [component instantiation](https://developers.google.com/maps/documentation/places/ios-sdk/places-ui-kit-overview).
The compact preview skips the component. Expanding reviews resizes the
same instance. A retry or reopening the cafe can create another billable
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
About Mugshot. Check both storefront accuracy and inline review behavior
when upgrading the SDK.
