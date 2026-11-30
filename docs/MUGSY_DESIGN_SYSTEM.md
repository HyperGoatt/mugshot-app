---
document_type: living
status: current
last_verified: 2026-11-30
---

## Smart reminder artwork — 2026-11-30

The [smart reminder catalog](MUGSY_SMART_REMINDERS.md) maps every logging message
to one approved pose and exact asset. All 18 existing catalog looks are bundled
for notification enrichment; no identity artwork is generated or altered.
Capability-two pushes use copy version two and artwork version three, preserving
legacy payload handling and text fallback. Activity resolves the persisted chosen
template, so its 44-point centered character matches the notification rather
than selecting a new family default. The development-only Reminder Studio shows
the full bank with explicit calendar fixtures and local presentation previews.
Earlier family-based artwork descriptions below retain their dated scope.


## Centered Activity and rich push themes — 2026-11-30

Activity's 44-point artwork is vertically centered against each message's complete
height, including wrapped copy. A shared Foundation family-to-asset map keeps
Activity, the copy registry and the service extension consistent. Version-two
push artwork uses the same approved guide, celebration, camera, cozy, builder,
notebook, heart and welcome-wave looks. Native thumbnail framing contains each
pose's measured alpha bounds plus a small transparent margin; the complete
original PNG remains intact. Existing social avatars and unread indicators share
the row's vertical center. [Notification contracts](NOTIFICATION_SYSTEM.md#rich-mugsy-pushes-and-owner-preview--2026-11-30)
own version compatibility, reflection enrichment and the explicit owner preview.


## Activity reminder themes — 2026-11-30

Activity selects an approved static catalog pose by reminder family, including
a notebook for Weekly Pour, heart for On This Day, celebration for the next
memory and a wave for returning. The [notification theme mapping](NOTIFICATION_SYSTEM.md#activity-inbox-amendment--2026-11-30)
is deterministic. Both Mugsy and social avatars use 44-point slots. Activity opts
into complete alpha-registered artwork filling that slot; other catalog consumers
retain their existing 84% occupancy. No source PNG, identity shape or palette
changes. The visible author subline is removed; the row's VoiceOver label keeps
Mugsy's source context.


## Feed refresh correction — 2026-11-30

Feed uses a single geometry-driven Mugsy refresh presentation rather than a
second system refresh spinner. The 112-point trigger matches its clipped reserved
region below the scope control, keeping the first post clear during release and
rebound. Pull progress fills the cup, loading holds a focused full-cup pose, and
success briefly settles into a delighted full-cup pose before closing the region.
Failure and cancellation do not celebrate success. A gesture arms its haptic at
most once; scope, account identity, background and disappearance cancel stale work.
An explicit Refresh feed accessibility action supports non-drag interaction.

Reduce Motion shows discrete static canonical poses without pour drops, spatial
tilt, lift or bounce. The immutable Mugsy identity and palette are unchanged.
Pure state contracts and the final normal/Reduce Motion refresh UI checks pass.
The [native review gallery](design/activity-inbox-2026-11-30/index.html) preserves
loading and finished states from passing cases. Development build 24 is installed
and launched on the owner's iPhone; visual hardware acceptance remains separate.


# Canonical Mugsy Design System

Status: canonical identity and native model; controlled pose expansion implemented in source. Distribution and device acceptance remain separate.

This document defines Mugsy's canonical construction, articulation, contextual props, occasional outfits, motion language, and product-placement rules. The system faithfully normalizes the existing character; it does not reinterpret or modernize him.

## Source of truth

`MugsyIdentityMaster` freezes the original 500-by-500 `MugsyNoWishlist` artwork byte for byte. It remains the front-facing proportion reference. The bookmark under crossed arms is a prop, not anatomy. Current `MugsyNoWishlist` is an updated positive pose; it is not allowed to redefine the identity master.

The [identity and pose contract](brand/identity/README.md) and its single specification own 18 reviewed generated poses, their named SwiftUI configurations, exact image hashes, alpha bounds, and protected native geometry. All generations use the immutable reference. Seven native core shapes remain byte-identical across this expansion.

Original versions of these supporting assets are archived under `docs/brand/identity/legacy-originals/` as expression, pose, and personality evidence:

- `MugsyNoWishlist`
- `MugsyNoFavorites`
- `MugsyNoCafes`
- `MugsyNoFriends`
- `MugsyComingSoon`

The code-native model remains the shared geometric authority. New generated PNGs are separate static renderings of named poses. Their semantic configuration is shared with the native rig; pixel-identical output is not claimed. The native asset names remain compatible while current images and accessories expand.

## Permanent identity rules

1. Mugsy is a softly hand-drawn white ceramic mug with controlled asymmetry.
2. Glasses are permanent and remain the strongest facial identity mark.
3. The handle remains on Mugsy's right in the canonical front view.
4. The ceramic body, elliptical rim, double-contour handle, small limbs, and compact feet retain the approved proportions.
5. Expressions come from brows, eyelids, pupils, gaze, cheeks, and mouth. Expressions never change anatomy.
6. Props and outfits are optional context layers. Removing them leaves a complete, recognizable Mugsy.
7. Mugsy keeps the same white ceramic palette on light and dark surfaces.
8. Coffee appears only inside the open rim. Liquid never recolors the ceramic body.

## Coordinate and proportion system

Mugsy is authored on a normalized 500 by 500 unit canvas. The immutable original master's alpha bounds are `x: 145, y: 154, width: 271, height: 274`. The canonical model occupies `x: 67, y: 65, width: 366, height: 370` after reference normalization.

The rim, body, handle, glasses, cheeks, and feet are acceptance anchors. Each normalized model anchor remains within 2% of the corresponding master anchor. Left and right hand attachment anchors remain stable so props can change without changing Mugsy's base anatomy.

Minor optical correction may remove accidental raster drift or inconsistent line weight. It must not alter the silhouette, personality, handle side, face placement, or limb proportions.

## Locked palette

| Token | Value | Use |
| --- | --- | --- |
| Ink | `#0C0C0C` | Primary contour, glasses, pupils, hands, feet, and prop detail |
| Ceramic base | `#F3F3F3` | Body, rim, handle, and eye whites |
| Highlight | `#F7F7F7` | Ceramic and lens highlights |
| Ceramic shadow | `#D7D6D6` | Rim depth, right-side shade, handle depth, and steam |
| Blush | `#E8B8B0` | Cheeks, tender props, and delighted mouth detail |
| Mugshot mint | `#B8E0C0` | Approved contextual accent; never a ceramic recolor |

No expression, prop, outfit, background, or product context may redefine these character colors.

## Contour hierarchy

Mugsy uses three contour tiers:

- Primary: body, rim, handle, glasses, arms, and legs.
- Detail: brows, mouth, inner rim, lens reflections, props, and outfit detail.
- Micro: the smallest supported inspection detail.

| Tier | Scale ratio | Minimum |
| --- | --- | --- |
| Primary | 0.009 of rendered size | 1.35 pt |
| Detail | 0.0065 of rendered size | 1.00 pt |
| Micro | 0.0045 of rendered size | 0.80 pt |

All contours use rounded caps and joins. Small imperfections should feel authored, never noisy or mechanically wobbled.

## Layer hierarchy

1. Double-contour handle and handle shade
2. Legs and feet
3. Asymmetric ceramic body, highlights, shade, rim, inner rim, coffee surface, and steam
4. Context outfit
5. Context prop
6. Arms and hands
7. Cheeks, eyes, pupils, brows, mouth, glasses, bridge, temples, and lens highlights

The body and handle use curved Bezier construction. A generic rounded rectangle is never an acceptable body substitute.

## Value-state interfaces

- `MugsyModelConfiguration` owns static value state.
- `MugsyExpression` defines neutral, curious, delighted, focused, tender, and concerned faces.
- `MugsyProp` defines stable context objects.
- `MugsyOutfit` defines rare wardrobe contexts.
- `MugsyArmPose` defines articulation without changing shoulder anatomy.
- `MugsyLegArticulation` defines planted-foot knee bend, body lowering, and weight shift without changing canonical leg or foot anchors.
- `MugsyLiquidState` defines visible drink surface and steam.
- `MugsyActionState` defines event and progress-driven product motion.
- `MugsySceneFamily` defines the ten positive semantic scene families.
- `MugsySceneResolver` maps real cafe and sip context to a deterministic scene.
- `MugsyPlacement` is the registry for approved app contexts.

## Dynamic empty-state scenes

Production photo-empty and true-empty surfaces use ten reusable families:

1. Cheerful Cafe Scout
2. Delighted Wishlist Holder
3. Happy Heart Keeper
4. Proud Camera Companion
5. Joyful Journal Keeper
6. Welcoming Friends Phone
7. Cozy Coffee Ritual
8. Excited First-Sip Celebration
9. Happy Builder
10. Playful Waving Mugsy

The context selects the family. A stable cafe or sip identifier selects one of
four pose, gaze, and coffee variants using a deterministic FNV-1a seed. Swift's
process-randomized `hashValue` is never used. Relationship meaning takes
precedence over entry point: visited, Want to Try, and Favorite resolve before
library, Map, Discovery, friends, or shared-list origin.

Every production scene uses a positive expression. Tender and concerned remain
authoring-only values for lineage and compatibility; they are not valid
production scene faces.

`MugsyPhotoPlaceholderView` is the shared size-aware presentation. Thumbnail,
identity, and card instances are static. One prominent hero may animate, and it
resolves to a static final pose under Reduce Motion. Loading, remote-image
failure, offline, privacy-hidden, removed, permission-denied, and unavailable
states never use the photo-empty renderer.

## Props

Approved prop states are:

- None
- Wishlist badge
- Favorite heart
- Guidebook and pen
- Friends phone
- Camera
- Journal notebook
- Builder tools
- Folded map and compass
- Coffee bean bag
- Matcha bowl and whisk
- Pour-over dripper and kettle
- Takeaway cup
- Tasting spoon

The Wishlist state always pairs the bookmark prop with `crossedOverProp`. Props use stable hand anchors, remain separate layers, do not erase permanent identity features, and are never required for recognition.

## Outfits

Approved outfit states are:

- Canonical
- Builder
- Cafe scout
- Camera companion
- Cozy ritual
- Barista apron

Outfits are exceptional rather than default. They may not cover the glasses, mirror the handle, recolor the ceramic, distort the rim, or change body proportions. The builder outfit is reserved for true coming-soon or maintenance contexts. Missing photography uses the camera treatment instead.

- Builder uses a mint apron, pocket, softly curved hard hat, and separate tools.
- Cafe scout uses a brimmed scouting hat and the existing guidebook; no strap crosses the face.
- Camera companion uses a camera and simple strap with a curious default expression.
- Cozy ritual uses a knitted lower-body wrap, warm drink, steam, and journal without obscuring the face.

## Motion language

`MugsyAnimatedView` wraps the static model. It uses interaction progress and one-shot state changes; it does not run an ambient timeline. `MugsyCelebrationLoopView` is the sole looping exception and exists only inside a visible accomplishment state.

- Pulling maps directly to coffee fill and gaze.
- Refreshing produces one restrained focused response with a full coffee surface and steam.
- Composer progress maps to drink fill; saving is focused; completion is delighted.
- Camera focus maps gaze to the focus point; capture and completion use short reactions.
- Recovery uses a curious, calm expression without implying sadness or blame.
- Approved interactive heroes and empty states may opt into wave-only or wave/hop/happy-dance tap cycles.
- A successful save may use one branded confetti burst and the scoped dance loop.
- The accomplishment dance must bend Mugsy's knees and lower the body over planted feet. Rigid whole-character wobble is not an approved substitute for leg articulation.
- Reactions pause when explicitly paused, when the scene is inactive, or under Reduce Motion.
- Haptics are owned by the interaction and fire once at meaningful thresholds.

### Feed refresh sequence

| Pull progress | Presentation |
| --- | --- |
| Rest | Nothing is rendered |
| 0–20% | First drop falls from beneath the selected feed pill; Mugsy looks toward the opening |
| 20–85% | Drop becomes a pour; coffee surface expands inside the rim |
| 85–100% | Pour reaches a full coffee surface and the threshold arms |
| Refreshing | Pour disappears; full coffee and restrained steam remain |
| Complete | Short delighted settle |

Under Reduce Motion, the same meaning is communicated through discrete states without spatial celebration.

## Product-placement registry

| Surface | Approved treatment |
| --- | --- |
| Onboarding | One delighted canonical hero |
| Authentication | One welcoming, positive canonical hero; no loop while typing |
| Feed | Coffee-fill refresh plus first-feed, friends, and filtered empty states |
| Map and Discovery | Guidebook and cafe scout treatment in empty or recovery states; never a persistent loaded-map overlay |
| Saved Favorites | Favorite heart |
| Saved Wishlist | Wishlist badge beneath crossed arms |
| Saved cafes | Relationship-aware scout, Wishlist, heart, or camera scene |
| Shared lists | Builder scene only for cafe-row placeholders; Lists workflows remain unchanged |
| Composer | Drink fill, focused save, delighted completion, curious recovery |
| Camera | Camera prop and strap, focus gaze, capture reaction, permission recovery |
| Friends | Friends phone |
| Journal and Profile | Journal notebook, cozy ritual, and cafe ranking states |
| Missing cafe photo | Deterministic relationship-aware scene; only authorized Mugshot media replaces it |
| Missing sip photo | Camera, journal, friends, or ritual scene based on provenance |
| True Coming Soon | Builder outfit and tools |
| Settings | Mugsy Studio and Motion Lab only; ordinary account controls remain quiet |

Mugsy does not appear persistently over a loaded map, inside every feed row, on destructive account confirmations, across privacy or legal screens, or as a looping distraction in scroll content.

## Forbidden deviations

- Replacing the body with a square, rounded rectangle, appliance, emoji, or generic cup icon
- Removing, minimizing, recoloring, or radically reshaping the glasses
- Changing white ceramic into a theme or dark-mode color
- Mirroring the canonical handle side
- Enlarging eyes or mouth into generic emoji anatomy
- Changing body, rim, handle, limb, or face proportions between expressions
- Treating a prop or outfit as permanent anatomy
- Adding random line wobble, inconsistent contour weights, blur, glow, or ornamental texture
- Generating a replacement character that merely resembles approved Mugsy
- Running character timelines in list cells or offscreen content

## Review and validation

The DEBUG-only Mugsy Studio includes:

- Ten positive production scene families with context labels
- Canonical inspection with reference overlay, grid, anchors, and contours
- Product-safe expression sheet
- Correct Wishlist comparison
- Prop, outfit, and arm-pose libraries
- Tap-reaction and accomplishment-motion inspection
- Pull-to-refresh coffee sequence
- 44, 72, 120, and 200 point scale checks
- Light and dark background checks
- Side-by-side comparison against all five approved assets
- Locked palette inspection

Validation requires token and geometry tests, value-state invariants, deterministic refresh mapping, placement-registry coverage, Debug and Release builds, simulator inspection, VoiceOver review, Dynamic Type review, Reduce Motion review, and confirmation that the retired prototype rig has no remaining callsites.
