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

For development build 78, use the **Mugshot** Cloud project
(`mugshot-477117`). The local key is limited to Places UI Kit and the
development iOS identifier. For a live simulator check, use the same
`.dev` identifier and matching extension identifiers. Leave the production
identifier off this key. Preserve the existing development reader flags
when updating the owner's phone.

On an explicitly authorized Debug run, `--debug-open-live-cafe` opens
Storyville Coffee at Pike Place Market in the normal Cafe Details sheet
after session restoration. It uses a known Google listing ID. Presentation
does not create a saved cafe, visit or catalog row. Closing the sheet
returns to normal app navigation. Each such launch can incur an Essentials
load. The option has no effect in Release or automated tests.

The standard [Place Details view](https://developers.google.com/maps/documentation/places/ios-sdk/place-details-ui-kit)
is billed per [component instantiation](https://developers.google.com/maps/documentation/places/ios-sdk/places-ui-kit-overview).
The compact preview skips the component. Expanding reviews resizes the
same instance. A retry or reopening the cafe can create another billable
load. The app does not issue a separate paid match or photo request.
Review [current prices](https://developers.google.com/maps/billing-and-pricing/pricing)
and set appropriate project quotas before rollout. UI tests, Xcode previews
and hosted unit tests skip automatic Google loads.

Before release, review Google's [attribution and privacy requirements](https://developers.google.com/maps/documentation/places/ios-sdk/policies),
the public privacy policy, App Store disclosures and SDK notices under
About Mugshot. Check both storefront accuracy and inline review behavior
when upgrading the SDK.
