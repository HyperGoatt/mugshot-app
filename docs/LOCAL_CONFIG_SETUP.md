# Local Config Setup

Date: 2026-07-01

Purpose: keep client-safe Supabase configuration local while allowing Xcode and Codex/XcodeBuildMCP to build the native app.

## Files

Tracked:

- `Config/Info.plist`
- `Config/SupabaseConfig.xcconfig`
- `Config/SupabaseConfig.local.xcconfig.example`

Ignored:

- `Config/SupabaseConfig.local.xcconfig`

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

Enable only Places UI Kit on an approved billed project. Restrict the key
to that API and the intended iOS bundle IDs. The development phone app uses
`co.mugshot.app.dev`. The default simulator uses `co.mugshot.app`. Client
keys can be recovered from app bundles. Keep the local file, build products
and logs private. Never use a server credential. Removing the local value and
rebuilding restores native-only behavior. Revoke the key in Cloud to stop
its use by existing builds.

For development builds 78 and 79, use the **Mugshot** Cloud project
(`mugshot-477117`). The local key is limited to Places UI Kit and the
development iOS identifier. For a live simulator check, use the same
`.dev` identifier and matching extension identifiers. Leave the production
identifier off this key. Preserve the existing development reader flags
when updating the owner's phone.

Build 79 supports a private, optional `Config/CafePilot.local.xcconfig`.
Set `MUGSHOT_PILOT_Debug_LINKS` to a Unix timestamp followed by
comma-separated `digest:googleID` entries. Use lowercase hex SHA-256 of
the UTF-8 string `apple:<provider ID>` or `cafe:<lowercase UUID>`.
Include only reviewed, unambiguous branches. Never commit local values.
These IDs are recoverable from a development bundle. The pilot expires in
30 days, rejects conflicting entries and cannot override a server result.
There is no Release lookup in the snapshot.

In Debug, Settings → Cafe field trip opens the sample list. The launch
arguments `--debug-open-live-cafe --cafe-stop=0` open the first public
Apple listing after session restoration. Indices 0 through 5 select stops.
Neither opening the list nor viewing a stop creates a visit or saved cafe.
The screen uses normal cafe actions, so an explicit save or sip is real.
Automated tests and Release do not present this tour on launch.

The standard [Place Details view](https://developers.google.com/maps/documentation/places/ios-sdk/place-details-ui-kit)
is billed per [component instantiation](https://developers.google.com/maps/documentation/places/ios-sdk/places-ui-kit-overview).
The compact preview skips the component. Expanding reviews resizes the
same instance. A retry or reopening the cafe can create another billable
load. Submitting a manual search creates a separate Essentials Place
Search component. Choosing a result can then load a details component.
No Pro component or separate photo request is used. The optional
[IDs-only batch tool](SUPABASE_RELEASE_WORKFLOW.md) has its own credential
and never runs in the app.
Review [current prices](https://developers.google.com/maps/billing-and-pricing/pricing)
and set appropriate project quotas before rollout. UI tests, Xcode previews
and hosted unit tests skip automatic Google loads.

Before release, review Google's [attribution and privacy requirements](https://developers.google.com/maps/documentation/places/ios-sdk/policies),
the public privacy policy, App Store disclosures and SDK notices under
About Mugshot. Check both storefront accuracy and inline review behavior
when upgrading the SDK.
