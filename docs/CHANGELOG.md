---
document_type: living
status: current
last_verified: 2027-01-01
---

## 2027-01-01 — Quick ingredients for drinks in development build 85

- From a saved syrup, foam or other homemade ingredient, choose **Use in a drink**. Tap **Oat latte** to add 6 oz of oat milk and 2 oz of espresso together, or pick a milk and a base separately.
- Change the milk, switch between espresso, matcha and hojicha, or edit the amounts in place. The original recipe and the amount of syrup in the drink stay intact. [See the recipe builder](HOME_RECIPES_IMPLEMENTATION.md#saved-recipes-and-home-in-add).

## 2027-01-01 — Home entry crash in development build 84

- Fixed a stack overflow on iPhone when choosing **Add → Log a Sip → Home**. The composer now builds the selected [Home step](HOME_RECIPES_IMPLEMENTATION.md#saved-recipes-and-home-in-add) in its own view. The screens, navigation and draft format are unchanged.
- Added a regression check for the size of the Home selection and a Simulator journey that switches between Home and Cafe, starts a quick log and returns to Home.

## 2027-01-01 — Private covers in development build 83

- An eligible cafe or recipe can keep one [private cover](SOCIAL_IMPORT_PILOT.md#private-recipe-and-cafe-covers) from the original post on this iPhone. It survives offline relaunches until replaced, hidden or removed with the import receipt. Mugshot excludes it from sync, backups, posts and collages.
- Automatic covers no longer expire when Mugshot goes into the background. An eligible save from build 82 can recover a cover when opened if its source still offers a usable image. For older saves, choose **Check for a post cover**, select the image and tap **Done**.
- Dismissing the remaining stops in a multi-cafe post keeps the source ineligible for an automatic photo.

## 2027-01-01 — Saved recipes and Home, development preview

- Open Recipes above Cafes and Lists. Keep one drink in Next up, browse by ingredient, organize private collections, or start a drink with just a name.
- Add → Home opens the shared Capture, Sip and Review screens. Log a usual with new photos and ratings, repeat a particular cup, or choose a suggested change. A new attempt leaves earlier cups intact.
- Syrups and foams have **Save batch**, private notes, yield and a photo. A batch belongs to the ingredient and never creates a drink post.
- The [sync candidate](SUPABASE_RELEASE_WORKFLOW.md#home-recipe-activity-compatibility) protects recipe history when an older client writes. It remains unapplied.
- A recipe stays private until the owner previews and approves directions for a specific audience. The [Home preview](HOME_RECIPES_IMPLEMENTATION.md#saved-recipes-and-home-in-add) keeps the existing distribution and backend gates.

## 2027-01-01 — Area search and cafe details, development build 81

- In Map, **All** searches the visible area for cafes and coffee shops
  through Apple Maps. New unrated places use mint pins. Moving the map
  can refresh the search. Partial results stay usable during a retry.
- In full Cafe Details, one Places UI Kit Essentials card requests hours
  and the address in **Overview**, with reviews in a separate tab.
  **More details** opens the large sheet, which fits the provider
  content when switching tabs or opening weekly hours.
- The [local Debug index](LOCAL_CONFIG_SETUP.md) expands automatic matching
  beyond the curated list. It contains 245,790 US business records from
  Overture Places. Each search still needs a unique eligible storefront.
  The app includes the data notices in Settings when the index is present.
- The review service remains undeployed. No TestFlight or production
  activation accompanies this change.

## 2027-01-01 — Cafe matching pilot, development build 80

- On opening full Cafe Details, look up eligible public storefronts by
  independently sourced name and address. Show a single likely result in
  Places UI Kit Essentials. Offer the location picker when uncertain.
- Remember choices and hide flagged listings for that viewer on this
  device. Undo an accidental flag in the picker. A local correction
  never changes another person's cafe.
  A server decision, including a withheld match, takes precedence.
- Limit automatic search to a [configured Debug development app](LOCAL_CONFIG_SETUP.md)
  with a separate iOS key. No migration deployment, production activation
  or TestFlight distribution.
- Installed development 0.5.3 (80) from `685fc2d` over 78 on the iPhone 16 Pro.
  All 59 backed-up files matched before launch. Coava in Portland returned
  a single ID and the live card confirmed that ID. TestFlight stayed at 9.

## 2027-01-01 — Reviewed cafe locations, development build 79

- Separate Google matches from cafe identity. Keep manual pins private,
  preserve existing visits and require a reviewed link for automatic details.
- Add a free IDs-only lookup tool and a batch classifier. Hold competing
  branch IDs and duplicate listings for human review.
- Add explicit location search, screen-only choices and an account-bound
  review inbox. Reports hide a verified listing for the reporting viewer.
  The [database change](SUPABASE_RELEASE_WORKFLOW.md) is local.
- Offer a Debug field trip to real Apple storefronts with no seeded visits.
  Support short-lived reviewed links in a locally configured Debug build.
  The local audit identified 52 pairs across 121 catalog rows. No
  production key, TestFlight upload or migration deployment.

## 2027-01-01 — Live Cafe Details in development build 78

- Use a development-only key in the Mugshot Cloud project for Places UI
  Kit Essentials. No production key, additional Places lookup or Pro use.
- Open a known public listing on demand in Debug without seeding a visit.
  The app showed real Storyville Coffee photos, current opening status
  and inline Google reviews on the Simulator.
- Avoid unverified coordinate queries. Apple-only cafes retain the map,
  native actions and external listing link.
- Installed development 0.5.3 (78) over 76 on the owner's iPhone 16 Pro.
  All 58 backed-up app and shared files matched before first launch.
  The in-app callback verified the requested Google ID on the phone.
  The separate TestFlight installation remained on build 9.

## 2027-01-01 — Cafe Details development preview

- Open a cafe from Map, Saved, Feed or Journal to see the address, Apple
  map, directions, saving options and Log a Sip. A compact Map preview
  waits for expansion before starting a Google request.
- Use the standard Places UI Kit for a matched listing when configured.
  Keep the closing time, photos and reviews together. The full listing
  opens separately. A missing match or key leaves the native screen usable.
- Separate shared cafe ratings from the personal reflection, sip scores
  and Google rating. Put personal history, friends and public sips into
  distinct groups. Keep private notes out of listing requests and sharing.
- This draft continues the development stack. No backend migration, app
  version change, physical installation or TestFlight handoff.

## 2026-12-31 — Review a repeat share in development build 77

- Reopen the same private cafe or recipe review from TikTok or Instagram.
  A repeat can continue an existing check and accept the result in the
  sheet. Undo remains exclusive to the share that created the request.
- Check the postal town on a complete storefront tag against Apple Maps.
  Combine duplicate evidence for a verified address, keep genuine branches
  distinct and present the addresses without a search field. The host app
  files accepted items on activation without another confirmation.
- A Simulator check with the reported public TikTok metadata, live Maps,
  a simulated model proposal and an isolated inbox returned one correct
  address. Direct share acceptance on both platforms remains open.
  No server, billing or distribution change.

## 2026-12-31 — Development build 76 on iPhone

- Development 0.5.3 (76) from `cb782da` installed over build 75 and
  launched on the paired iPhone. All 53 compared files matched their
  backups before launch. Production stayed on build 8. Owner testing
  remains open. No TestFlight upload.

## 2026-12-31 — Linked orders live and shared posts in development

- [Linked orders and cafe rating privacy](LINKED_ORDERS.md) are live for
  compatible apps including build 75. The Feed bell shows invitations.
- Development candidate 76 brings the Feed post design to Journal and
  other detail routes, preserves private owner actions and entries,
  tightens short caption spacing, and keeps portrait previews clear
  of the tab bar where space permits.
- Activity → Shared adds Received and Sent for post shares. Sending keeps
  the original post audience. Confirmation points the sender back to Sent.

## 2026-12-31 — Five tabs in development build 75

- Development 0.5.3 (75) combines Map, Feed, Add, Saved and Journal with
  build 74's Apple Maps lookup. It installed over build 74 and launched
  on the paired iPhone. All 53 compared files matched before launch.
- [Owner review and live checks](CURRENT_PRODUCT_STATUS.md#five-tab-development-build--2026-12-31)
  remain open. No hosted or TestFlight changes were made.

## 2026-12-31 — Friends Feed and linked orders

- Feed opens on Friends. Portrait photos, captions, separate ratings and
  inline replies lead into a post with a collapsible journal. The owner's
  Journal keeps its own calendar, editing and private entry views.
- [Linked orders](LINKED_ORDERS.md) let friends join the same cafe outing
  with the usual Log a Sip flow or a post they already shared. Each person
  keeps their own post. A separate setting controls the cafe rating.
- The later deployment is recorded above. Review with friends on iPhone
  and distribution remain open.

## 2026-12-31 — Automatic cafe lookup in development build 74

- Mugsy tries shorter business names when the original Apple Maps query
  misses, keeping the same city, region and neighborhood. One compatible
  address is ready for **Save to Want to Try**. A successful tap closes
  the sheet. Multiple branches still need a choice.
- Verified [one enhanced TikTok result](SOCIAL_IMPORT_PILOT.md#testing-enhanced-imports)
  in build 72. The address needed manual correction in that build.
  The private pilot, server and spending limit are unchanged.

## 2026-12-31 — Confirm a find in the share sheet

- Added an inline Apple Maps address, alternate branch selection and an
  expanded recipe with editable amounts. The share sheet records the
  decision once. A private notice names new library items after delivery.
- Added an optional, short-lived import pass for the development share
  extension. It uses the existing opt-in, queue, job identity and monthly
  pilot budget. See [pilot status](SUPABASE_RELEASE_WORKFLOW.md#share-sheet-access).
- Added review-only matching for shortened business names with compatible
  geography. New recipe imports recognize separated uppercase C for cups.
- Deployed the share function to the one-account pilot. Build 72 launched
  on the paired iPhone and the server issued its first import pass.
  The first live share and the subsequent address fix are recorded above.

## 2026-12-31 — Enhanced imports on one iPhone

- Enabled the [private pilot](SUPABASE_RELEASE_WORKFLOW.md#private-social-import-pilot)
  for one signed-in account on development build 71. The initial grant
  allowed 25 requests with a $5 monthly ceiling.
- Confirmed the setting on the iPhone. A separate synthetic job ran
  through the hosted queue and OpenAI. Direct shares with enhanced
  processing still need testing on both platforms.
- Removed the request count and end date for that account and raised
  the shared pilot ceiling to $10 per UTC month. Kept the existing
  opt-in, charges and duplicate checks. No app update is required.

## 2026-12-30 — Private social imports in development build 71

- Queue an eligible public share privately before opening the post. Done
  leaves the request in Saved. Undo applies only to the new request.
- Group Imports by progress and open the matching library item from a
  receipt. Keep unverified branches and disputed recipe parts together.
- Select timed text and images across the supported public movie. Add
  an explicit, revocable choice to check future shares with OpenAI.
- Add a [hosted job and spending limit](SUPABASE_RELEASE_WORKFLOW.md)
  for both import paths. Hosted processing remains off. See the
  [pilot and outstanding acceptance checks](SOCIAL_IMPORT_PILOT.md).

## 2026-12-30 — Saved and Map

- Saved gives Recipes and My cafes separate space. Each cafe has its own
  card. Search, filters and sorting determine which places open on Map.
- The map shows the matching places in Saved order and counts missing
  locations. Back to Saved keeps the search. Clearing the selection
  restores the usual map filters.
- Updated map search, discovery filters and the cafe sheet shared by
  both tabs. The location button stays in place during a warning and
  Save note stays above the keyboard while editing a private note.

## 2026-12-30 — Log a sip and share its photos

- Add keeps the draft through setup, separate ratings, notes and review.
  A saved receipt shows the drink, place, ratings and audience.
- Share opens the iOS share sheet with a Receipt collage. Edit collage offers
  Prints and Edge, photo selection, ordering, crops and a choice of Story or
  Post size. The [sharing rules](REPAIR_SHARING_STATUS.md#sharing-a-saved-sip)
  describe which details can leave the app.

## 2026-12-30 — Find a sip by photo, drink or day

- Feed fits a portrait post, a two-line caption and its actions above the
  floating tab bar at standard iPhone text sizes. The three audience filters
  stay in place while the pictures scroll beneath the glass.
- Journal separates the profile from compact Recent sips cards. See all
  opens the photo calendar. Pick a day, switch to the dated list or search
  for a word from a note.
- Each card pairs the drink and cafe with their own recorded ratings. In
  [post detail](CURRENT_PRODUCT_STATUS.md#feed-journal-and-sip-details--2026-12-30),
  tap the journal to hide or reveal the notes. The Mugshot score has its
  own receipt and a Mugsy stamp.
- Made the recipe card row replacement and its test inputs explicit so
  Xcode 26.2 can compile the existing shared-post reader and tests.

## 2026-12-27 — Check the full set of possible cafe branches

- [Build 67](SOCIAL_IMPORT_PILOT.md#checking-visits-and-branches-in-build-67) checks for competing locations before limiting the
  list of addresses. A busy video can still supply another stop
  through speech or subtitles.
- Read a larger text image from eligible high resolution videos
  while keeping the existing maximum number of pixels.

## 2026-12-27 — Read more of a spoken recipe or cafe visit

- [Build 66](SOCIAL_IMPORT_PILOT.md#reading-names-amounts-and-subtitles-in-build-66) can read timed text inside a public video and
  check a spoken visit when a map search finds no address.
  A name without a verified location still needs a choice.
- A second local speech model can flag a correction when the
  primary model lacks the language or a usable audio format.
  Its suggestions need review. Check amounts and steps on
  recipes recovered from frames alone.
- A second share of the same verified post can retract a
  suggestion even if that check returns no results. The
  original request keeps the warning through a retry.
- A dispute about a linked preparation also blocks quick
  confirmation of the parent drink. A corrected visit can
  retire an earlier suggestion without choosing a replacement.

## 2026-12-27 — Keep corrections with the right drink or cafe

- [Build 65](SOCIAL_IMPORT_PILOT.md#checking-corrections-and-retries-in-build-65) compares written and spoken amounts, including
  fractions. A missing dose or a conflicting amount can send
  a recipe to review. An explicit withdrawal can remove a
  suggestion without erasing a second drink or stop.
- If the post offers a cover that cannot be read, the movie
  check is incomplete. An empty partial check keeps its status
  in Saved. A paused check can resume with **Try again**.
- A verified post and creator stay together through a provider
  interruption. This remains a private development pilot.

## 2026-12-27 — Check the last ingredient and the town

- [Build 64](SOCIAL_IMPORT_PILOT.md#checking-directions-and-regions-in-build-64) can read a preparation step that starts on the
  same line as the last ingredient. Alternatives, missing
  amounts and contradictory instructions still need review.
- A two-letter region printed with a single shop and town can
  rule out an address. If later evidence disagrees, Mugshot
  can take the suggestion back while keeping the shop name.
  No location is chosen on the strength of a region alone.
- Private development checks only. The distribution setting,
  saved formats and external services are unchanged.

## 2026-12-27 — Keep the source of each shared detail

- [Build 63](SOCIAL_IMPORT_PILOT.md#checking-shared-titles-signs-and-recipe-cards-in-build-63) can retain a public business tag for review when
  a video shows the matching sign, street and town as the speaker
  points out the address. A different street or a request to
  withhold the address still blocks the suggestion.
- Read a longer structured title and keep the original place
  search boundary. A title or attached thumbnail can also
  add a warning on a repeat share of a pending link.
- Check a printed dose for a missed fraction. Let one correction
  name several recipes with different amounts. The reader can
  ask the person to review a dose without changing its value.
  This remains a private development feature.

## 2026-12-26 — Check each recipe and place before saving

- [Build 62](SOCIAL_IMPORT_PILOT.md#checking-the-evidence-for-each-recipe-and-place-in-build-62) keeps a serving size with its recipe in a photo
  collection. A correction about one syrup can leave another
  syrup alone, even when they use the same ingredient. A generic
  caption can lead to a complete recipe in the narration. When
  two independent drinks have different ingredients and methods,
  review them separately.
- The reader can take a second look at a printed column of
  amounts. A conflicting fraction can leave an amount open
  for review. The reader never fills it from the second guess.
- A caption about making coffee at home can be about a drink
  alone. A guide can share one location across multiple stops.
  When a city named later conflicts with the city tag, check
  the shop before choosing an address. When a shared title
  rules out a cafe, reopening a pending post keeps that decision
  for the rest of the check.
  The feature remains in the private development pilot.

## 2026-12-26 — Verify the address and the serving

- [Build 61](SOCIAL_IMPORT_PILOT.md#checking-the-address-and-the-serving-in-build-61)
  shows both the name on a location tag and the suggested listing
  when they differ. A numbered guide can identify more than one
  cafe. A request to keep places private can stop a lookup.
- A missing number can appear as **Unclear (tsp)**. Check a disputed
  measure, an ingredient the creator removed or an unfinished method
  before saving.
- Two links to the same post can bring the same library a more
  complete answer. A changed result goes to private review.
  The direct reader remains in the development pilot.

## 2026-12-26 — Check each coffee stop and each ingredient

- [Build 60](SOCIAL_IMPORT_PILOT.md#reading-coffee-guides-and-recipe-cards-in-build-60)
  can check a list of cafes under one town heading. A spoken visit
  can support a matching sign later in the same recording. Mixed
  lists, conflicting places and private details can block a search.
- Check the labels, numbers and units across a recipe card. A
  hard-to-read fraction can leave the ingredient without an amount.
  Compare equivalent measures before asking for confirmation.
- The direct reader remains in the private development pilot.

## 2026-12-26 — Check alternate descriptions and spoken additions

- [Build 59](SOCIAL_IMPORT_PILOT.md#reading-alternate-descriptions-in-build-59)
  can complete a shortened TikTok caption from matching versions and
  read more image and video descriptions. A location can still have a
  useful category when the platform leaves its first field blank.
- A complete account of making a drink can add a measured ingredient
  to the written list for private review. Retain the original method.
  Keep conflicting caption amounts out of quick confirmation.
- The direct reader remains in the private pilot.

## 2026-12-26 — Keep cafe visits and drink amounts in context

- [Build 58](SOCIAL_IMPORT_PILOT.md#checking-visits-and-amounts-in-build-58)
  checks for named coffee stops in captions, image descriptions,
  signs and speech. Separate the towns on a trip. Hold back a
  lookup when the destination is unclear. Keep the first retry
  after losing a connection to the video.
- Keep the stated kitchen unit in more languages. Review a changed
  amount, an extra measure in a direction or an unclear recipe for a
  homemade ingredient. Keep numbered instructions separate.
- This is a private development update.

## 2026-12-26 — Compare the caption with the rest of the post

- [Build 57](SOCIAL_IMPORT_PILOT.md#reconciling-a-caption-and-its-media-in-build-57)
  can read an explicit cafe description outside the name and put
  the matching town first when checking addresses. Review multiple
  possible branches before choosing a place. A skipped stop on a tour
  should not erase a different shop on the same screen.
- Compare the early drink with the other measurements, photos and
  instructions. Preserve distinct servings and preparations when
  there is no clear dose linking them. Ask for review when an extra
  ingredient appears later. Preserve the card while editing. Keep
  estimates and missing amounts distinct from exact measurements.
- The direct reader remains a private development feature.

## 2026-12-26 — Review drink portions and homemade preparations together

- [Build 56](SOCIAL_IMPORT_PILOT.md#keeping-a-preparation-with-its-drink-in-build-56)
  checks a short list for unmeasured ingredients and ranges. Leave
  ambiguous amounts for review, including a quantity written as
  two alternatives. A complete caption can still be confirmed early.
- Keep resting and cooling instructions with the relevant preparation.
  If two clearly separated cards each have their own method, keep
  them separate for review. An introductory title can push a batch
  heading into the ingredient list. Check the other cards before
  deciding whether a drink is complete.
- Update an unchanged preview if the full reading includes exactly
  the same preparation in a drink. Preserve edits and choices.
- Read city-first recommendations and the heading above a cafe tour.
  Keep spoken stop labels apart from the town. A menu or product
  mention can look like a place and still requires care.

## 2026-12-26 — Check the whole reading before saving

- [Build 55](SOCIAL_IMPORT_PILOT.md#checking-the-whole-reading-in-build-55)
  keeps complete sentences in long speech segments. Check for a request to
  keep a location private or a warning about the use of a mixture before
  selecting material for matching.
- Keep opening hours separate from a cafe's name and town. A creator who
  skipped a meal can still have visited the shop. Keep explicit visit
  clues available beside a recipe. Reuse identical directory searches
  during the same read, checking each branch independently.
- Show discrepancies between an ingredient list and a creator's correction
  for review. Check for measured serving instructions inside a batch and
  references between otherwise separate drinks.
- Resolve pending shares of the same verified post in either arrival
  order. A timeout should not erase a successful result. Keep the
  original request and respect restrictions from both shares.

## 2026-12-26 — Keep useful details when a shared post is incomplete

- [Build 54](SOCIAL_IMPORT_PILOT.md#reviewing-incomplete-posts-in-build-54)
  keeps the spoken words from a timed cue with a speaker or language
  label. An unreadable advertised track can hide a correction. Keep
  the draft for review.
- Check a slide's own description even when the album repeats its
  introduction. Preserve an independent measured caption when a photo
  fails. A later successful read of the same post can recover details
  for a pending share without clearing either share's restrictions.
- Stop a canceled directory search or read without rewriting the
  pending entry or continuing into the next request.
- Read aligned name and amount columns with repeated label punctuation.
  A space lost inside a mixed fraction can change the dose. Leave that
  value for review. Check a preparation and its measured use separately
  even when the dose comes just before the serving heading.
- A syrup preview can become one drink with its syrup linked when the
  full recipe matches exactly. Keep a personal edit or open editor in
  place and leave the second copy unselected.
- Look for untagged visits on short title cards, in a review or in an
  unnumbered tour. Keep a city and its individual districts separate.
  A route heading alone cannot select a branch.

## 2026-12-26 — Match recipe cards and cafe addresses across a shared post

- [Build 53](SOCIAL_IMPORT_PILOT.md#reading-cards-and-addresses-in-build-53)
  can recover a repeated ingredient and amount layout, consecutive
  instructions in photo descriptions, and a separately measured
  serving that uses a homemade preparation. An explicit correction
  can require review even when it supplies no new amount.
- Keep numbered cafe addresses out of drink amounts. A later card can
  refine the right stop without choosing a branch. Automatic Maps
  searches use name and locality. Compare the street on the phone.
- Keep the creator and verified post on a failed transfer. Check the
  same post on retry. A measured list without a method, an incomplete
  transcript or a linked preparation from different sources can stay
  in private review.
- Build 53 passed 817 iOS tests and 31 companion checks. Ten
  Simulator share checks covered nine public links, relaunch,
  duplicate handling and a tour that expanded from two to 16
  suggestions in review. A new 36-post offline check found complete
  results in seven of 30 relevant posts. Untagged locations and
  separating a homemade preparation from its use were weak.

## 2026-12-26 — Keep each preparation with its own ingredient list

- [Build 52](SOCIAL_IMPORT_PILOT.md#separating-recipes-in-build-52)
  compares repeated measures and methods before offering another
  recipe. A serving suggestion or equipment labels can no longer
  supply a second recipe in the tested cases. Keep independent
  methods and new ingredients available for review.
- The iOS checks passed across 21 suites. The Simulator checked nine
  public links through Share and reopened the two confirmed items.
  The second iPhone check is pending. The first independent
  48-post check found useful details in 30 of 40 relevant posts.
  Only 16 were complete. Ingredient placement, mixed posts, place
  addresses and homemade batch links still need care.

## 2026-12-26 — Read more of a shared post in development

- [Build 51](SOCIAL_IMPORT_PILOT.md#reading-the-whole-post-in-build-51)
  checks the post's caption, tagged place, available subtitles, speech,
  images and text across the movie. A single post can include a drink,
  its ingredients and batches, and several places in visiting order.
- Early results can finish in the sheet or in Saved. Conflicting
  directions, quantities and addresses need review. A repeat share
  can find the same private request even if the link changes form.
- An unreadable URL in the Debug extension cannot turn accompanying
  text into a Maps search. Closing the sheet cancels intake and search.
  Direct public reads remain a private Debug test. Backend and paid
  analysis settings are unchanged.
- Build 51 installed and launched over build 50. All 51 compared files
  matched. The isolated iPhone check found suggestions for five TikToks
  and two Reels. It also surfaced an extra recipe card for a spoken
  serving suggestion. These reads do not establish accuracy for every
  post or direct sharing from the two social apps.

## 2026-12-26 — Verify the city match on iPhone

- Development 0.5.3 (50) installed over build 49. All 51 compared files
  matched before launch. The separate app stayed unchanged.
- The [isolated reader](SOCIAL_IMPORT_PILOT.md#city-tags-and-cafe-filters-in-build-50)
  found one address for the missed TikTok, finished reading the video
  and kept the choice private. The helper was removed. Mugshot Dev
  launched and its running process was verified. Native sharing from
  TikTok and the owner's review of Saved remain separate checks.

## 2026-12-25 — Find a cafe by its city tag and filter Saved

- The [build 50 reader](SOCIAL_IMPORT_PILOT.md#city-tags-and-cafe-filters-in-build-50)
  uses a tagged city with a cafe name in the caption, video or narration.
  It can preview one matching coffee shop while checking the opening
  frames. The person saving it confirms the Maps listing.
- Favorites, Want to Try and All Cafes have separate filters for city,
  visits, personal score and saved details. Preview the count, cancel
  edits or remove filters while keeping the current search.
- A URL-only Simulator share recovered the previously missed cafe.
  The new result replaced a link-only bookmark on a separate check.
  All 303 focused tests passed. Six Saved UI scenarios covered the
  filters, offline search, largest text setting and recovery. The
  reader remains opt-in for Debug.

## 2026-12-23 — Find a cafe from a Reel and show Mugsy at work

- The opt-in [build 49 reader](SOCIAL_IMPORT_PILOT.md#instagram-locations-and-share-feedback-in-build-49)
  can use a public Reel's location even without a spoken name. A city
  tag can narrow down one cafe pinned above a numbered street in the
  caption. The sheet distinguishes the source of each clue and leaves
  the Maps choice to the person saving it.
- Frame sampling leaves room for the end of the video track when
  audio runs slightly longer. The reader still reports missing frames.
- Mugsy checks the post, looks at the map and reacts to a result.
  Reduce Motion keeps the poses still. Haptics mark key actions,
  including successful confirmation, without repeating as the video runs.
- The isolated iPhone reader found the same single address as the
  Simulator. All 293 focused tests passed. Development 0.5.3 (49)
  replaced build 48 in place. All 55 compared files matched before
  launch. No service, subscription, backend or distribution change.

## 2026-12-23 — Check a TikTok cafe tag against Apple Maps

- In the opt-in development reader, a post can identify a cafe even
  when the creator never says its name. A supported business tag, a
  written neighborhood and a closely matching caption can point to
  one venue. Descriptive sentences no longer count as separate stops
  in the reported case.
- The sheet shows the source name and the matching Maps address together.
  The person confirms the listing before it enters Want to Try. An
  untouched earlier review containing only narration can be checked again.
- [Build 48 checks](SOCIAL_IMPORT_PILOT.md#tagged-cafe-review-in-build-48)
  cover the original link, deferred review and duplicate prevention.
  The isolated iPhone reader found the same address. Development
  0.5.3 (48) launched in place after all 55 compared files matched.
  No new service, database change, location permission or release rollout.

## 2026-12-23 — Recover recipes from TikTok slides, speech and captions

- Development 0.5.3 (47) reads eligible public TikTok photo posts in order.
  It can follow a recipe onto the next slide, find separate drinks in
  one caption and compare a syrup title with spoken directions.
  Reconstructed recipes wait for confirmation. Unclear amounts stay open.
- [Four URL-only shares](SOCIAL_IMPORT_PILOT.md#tiktok-recipe-recovery-in-build-47)
  through the Simulator share sheet produced four drinks and seven
  components including two linked preparations. All four bookmarks created
  with the previous build also reached review through **Check again**.
  The same reader recovered all four in an isolated iPhone test.
  Build 47 launched in place after 54 files matched. The direct reader
  remains a private, opt-in Debug test.

## 2026-12-23 — Review the cafe branch shown in a video

- Development 0.5.3 (46) can find other local branches when a roundup
  returns one qualified name. A unique match to the sign appears first
  on expansion. The person chooses the address. New results never reorder
  an open list or replace a choice.
- All 265 focused tests passed in 17 suites. The Simulator saved the
  indicated branch, reopened it and recognized the repeat share. An
  [isolated extension on iPhone](SOCIAL_IMPORT_PILOT.md#branch-review-on-iphone)
  checked all three ordinary URLs. Build 46 launched in place and all 54
  compared files matched. Source-app acceptance and distribution remain open.

## 2026-12-23 — Check a public TikTok or Reel on the iPhone

- Development 0.5.3 (45) adds an opt-in [on-device reader](SOCIAL_IMPORT_PILOT.md#on-device-public-video-test).
  A single link can show a written recipe or cafe candidates first.
  Mugshot then checks the public movie, samples frames and uses installed
  English speech recognition. The phone needs no Mac or new service.
- A delayed request stays with the originating library. An interrupted
  request can retry once. A blocked post leaves a private link. A measured
  caption can still be confirmed when the movie is unavailable. The sheet
  distinguishes captions, checked frames, complete and partial reads.
- The unpaired Simulator exercised the system share sheet, two TikToks
  and one Reel. All 262 focused tests passed across 17 suites. Twelve
  Simulator flow checks passed. Build 45 launched on the owner's iPhone
  with all 54 checked files preserved. An isolated iPhone reader checked
  all three videos and recovered a spoken step. The installed extension
  recognized the repeated links. The broader platform matrix, distribution
  approval and TestFlight remain open.

## 2026-12-23 — Share a new public video and review a recipe correction

- Added an opt-in public video session to the development reader in
  0.5.3 (43). A tester can share a public TikTok video or Instagram Reel
  without registering a URL first. The Mac checks an encrypted request
  for a single post. A saved bookmark cannot start a new request. Fixed
  list mode remains available. The share sheet title stays legible on
  the light background.
- The owner saw a checked Reel in build 42 and shared a new TikTok on
  build 43. The Mac checked the movie in 8.69 seconds. The first recipe
  incorrectly treated subtitles and promotional text as ingredients.
  Build 44 reads a long list with numbered instructions, retains optional
  additions and checks conflicting amounts. **Review corrected recipe**
  can use a matching cached result. A confirmed edit preserves the
  original version and note. There is no automatic rewrite.
- [Paired Mac results](SOCIAL_IMPORT_PILOT.md#public-video-test-on-builds-43-and-44)
  include four URL-only Simulator imports, repeat and deferred saves,
  correction and an unrelated-video control. Passed 250 focused iOS tests
  in 16 suites, 31 Mac tests and 12 Simulator flow tests. Both builds
  launched in place on the development iPhone. All 54 checked files
  matched across each install. Readback after launch found the original
  TikTok drink once. Physical acceptance of the edit remains open.
- This test uses a paired Mac and local processing. No new API charge,
  hosted deployment, production app update or TestFlight handoff.

## 2026-12-23 — Reading three approved posts from a URL

- Added a [paired Mac experiment](SOCIAL_IMPORT_PILOT.md#paired-mac-test)
  in development 0.5.3 (42). The Mac checks each approved creator and
  post, returns the caption and then reads the video with FFmpeg, Vision
  and local Whisper. Apple developer tools deliver encrypted results to
  the active library. No account cookies, firewall change, hosted
  deployment or additional paid API were used.
- Shared the three approved URLs through the Simulator share sheet
  without extra text or media. A drink and its linked batch, a standalone
  syrup and two chosen cafes survived relaunch. Two uncertain locations
  stayed in review. Confirming a measured recipe early still allowed a
  verified spoken step to arrive without a second confirmation.
- Fixed a crash during deferred confirmation, a foreground callback
  trying to reopen a locked inbox, duplicate short links and a final
  address obscured by the save button. Verified interrupted cafe recovery
  and repeat receipts. Passed 241 focused iOS tests in 16 suites and
  eight Simulator UI tests for the links and saved results.
- Replayed the same three movies offline with the captions removed.
  The Mac now skips unrelated screen labels and offers limited spoken
  details for review. Passed three additional Simulator UI tests and
  23 Mac checks. No caption-free result qualified for automatic saving.
- Installed and launched build 42 over 40 on the paired iPhone. All
  53 checked files matched before launch. Both TikTok requests received
  caption and video replies on the phone. Native screen and save
  acceptance, wider access and distribution remain open.

## 2026-12-22 — iPhone video access and spoken directions

- [Measured three native shares](SOCIAL_IMPORT_PILOT.md#iphone-share-checks)
  on development build 36. Two TikToks and one Instagram Reel each
  supplied only a link. Two separate Apple preview APIs identified the
  posts without offering playable media. The controlled matrix remains
  open. No third-party acquisition service was enabled.
- Verified local frame reading and English speech on generated iPhone
  controls. Corrected an instruction beginning with “finish with” that
  appeared as an ingredient. Keep spoken amounts reviewable and avoid
  treating an instruction ending in syrup or foam as a new batch.
- Signed development 0.5.3 (37) and its three extensions passed local
  signing and configuration checks. The focused iOS Simulator run passed
  78 tests in six suites. No distribution change.

## 2026-12-22 — Faster review of shared posts

- Reopen the owner's existing import before repeating image recognition.
  Keep richer shares eligible to replace bookmarks. Display the handle
  from a verified post address when available. Keep a host photo transient.
  Show receipt names only for committed results. Distinguish pending locations
  from those already in Want to Try.
- Avoid canceling and repeating a preview during same-account activation.
  Show amounts without an extra tap on short, single recipes.
- Recover measured bullet recipes, ingredients listed after a preparation
  step and cafe lists with line breaks inside business tags. For one fully
  measured caption, keep confirmation visible while scrolling. Require
  a deliberate tap before filing the recipe and its selected components.
- Show cafe names together. Check up to three addresses at a time and
  offer branch choices in expandable rows. Remove unrelated out-of-town
  suggestions and require confirmation for an exact restaurant match.
- Match singular and plural Instagram Reel routes with the same exact ID.
  Keep verified creator credit through a richer share and recover a bookmark
  upgrade interrupted between writes. Read supplied videos up to two minutes
  locally with the same 48 MiB and 45-frame limits. The optional model input
  limits are unchanged.
- The [access pilot](SOCIAL_IMPORT_PILOT.md) is still open. Two TikTok
  links and two Instagram links produced no automatic cafe or recipe saves
  in the Simulator. No external video service was enabled.
- A separate Simulator sender supplied three actual captions. Two confirmed
  cafes and three recipe records persisted. Two locations stayed in review.
  Repeat shares reopened the same results.
- Development 0.5.3 (36) replaced build 35 on the paired iPhone. The checked
  files matched before first launch and the five main tabs appeared.
  Native TikTok and Instagram acceptance remains open.

## 2026-12-22 — Post previews and visual recipe reading

- In Debug, check a host thumbnail or, after **Save when ready**, the
  system preview of a single TikTok or Instagram link. Keep an unreadable
  post as a private link and allow a later check or richer share. Fix a
  lingering **Reading** status when a check moves a post to Saved links.
- Read adjacent cafe and drink labels and scrolling recipe text. Separate
  a serving from a homemade batch, ignore screen controls and retain
  alternatives. No file picker is required by the social flow.
- Add a disabled [visual analysis pilot](SOCIAL_IMPORT_PILOT.md) and an
  undeployed, account-limited Supabase function. Synthetic OpenAI tests
  used no personal media. The two tested TikTok previews yielded no usable
  cafes or recipes. Full post access and phone acceptance remain open.

## 2026-12-22 — Private social import preview

- Accept locally supplied TikTok and Instagram post details, images and
  short movie files in Debug. Keep a link when the post cannot be read.
- Review cafes, drinks and linked batches in one sheet. Save clear results
  privately, resume pending work in Saved and preserve notes and favorites.
- Add an opt-in 30-minute device check with a content-free report. The
  [access pilot](SOCIAL_IMPORT_PILOT.md) remains open for both platforms.
  No general link reader, remote migration or distribution change.

## 2026-12-21 — Home recipe library preview

- Add one editable recipe review for the iOS share sheet, pasted text, chosen
  screenshots and supported websites. Keep links and unfinished captions for later.
- Save a drink and selected homemade parts together. Find them by photo or
  ingredient. Reuse a component, pin a favorite, make a one-off change or
  explicitly keep an amount as a personal version.
- Use the shared Capture, Sip and Review screens for Home. Save the private
  sip before an optional post. Keep source material and reminders private.
- Add an owner-only compatibility migration and disposable tests. Distribution
  stays on the previous route pending the
  [library rollout checks](HOME_RECIPES_IMPLEMENTATION.md).

## 2026-12-12 — Native Journal and capture review

- Correct the [Journal comparison](audits/native-redesign-2026-12-12/README.md#recognition-experiment).
  The first prototype used 132 pt for a missing photo and 225 pt for a
  photograph. This correction leaves the selected layout unchanged.
- Keep the active tab in reach when reminder, session and safety notices
  arrive together. Let people scroll the notices, open the full explanation
  or review a safety decision at the largest text size.
- Keep the example email address in the app’s text color so it
  no longer looks like a link. Retain the field’s Email label.
- Put the required public name and username before the optional photo
  in Edit profile. Give filled fields their own accessibility labels.
  Include the field padding in taps during sign-in, recovery, setup,
  profile and sip editing and verification. Keep the field in view
  during correction and keep the keyboard’s Done separate from Cancel.
- Keep a scroll in the score editor from opening Add or Rename on iOS 18.
  At larger accessibility sizes, put the audience summary above Publish
  to leave room for scrolling.
- Distinguish a private Home make from a new Friends post. Show the
  audience approved for the attached instructions separately from the
  recipe in the post, including when only the protected approval remains.
  Explain that a Friends attachment cannot narrow an already public version.
- Put Add my own beside the suggestions. Keep the score editor open after
  adding or cancelling a custom criterion. Give the whole drink field a tap
  target and open the cafe picker when the details sheet finishes closing.
- Give Map and Choose a cafe the same full-height input target. Keep the
  location action available while typing and clear the query separately.
- Keep tags clear of Edit and show search errors separately from no matches.
  Show the complete recipe source and distinguish permission to reuse
  instructions from the audience for the sip.
- Keep the recipient and note fixed while sending a recommendation. Explain
  an uncertain delivery. Wait for counts before showing reaction filters.
  Keep blocked identities legible and the pending Unblock target stable.
- Restore space around invitation roles, recommendation titles,
  recipe versions and the status of a private make.
- Warn when an additional signed-in cafe sip inherits the visit audience.
  A Private selection can still lead to a public sip. Keep the warning
  after saving. Distinguish the chosen audience from a missing or different
  returned audience in the receipt and sharing preview.
- Say when a server save is unconfirmed. Describe pending setup separately
  from the confirmed save, including for Private sips.
- Name the audience in the first-save notice. Keep an existing profile
  opt-out visible. Explain what Close does while the request is pending.
- Identify the notes covered by the Raw note choice. Repeat their audience
  on the save action. Keep the full local caption and private note fields
  above the keyboard on compact phones.
- Use Review Mugshot before saving. Distinguish a confirmed Private sip
  from a post. Show how many saves need attention and identify any
  unchecked sip before offering to finish a recovery.
- Explain the required setting name in Elsewhere. Keep the setting score
  optional and point the receipt to Journal.
- Keep the existing cafe and member counts when a list summary has no
  details. Show the empty state only for a known empty list. Keep a
  confirmed Follow or newly loaded comment when an older response arrives.
  Keep the latest action error visible, with Reload for missing details.
  Show the sign-in prompt even when the list could not load.
- Separate permission from the person who receives a list invitation.
  Scrolling within a long name leaves the selection alone. Use singular
  wording in visible and spoken counts for one cafe, sip or reaction.
- Show the audience returned for a cafe list even when it has a note.
  Warn when an edit could end in Private or remove a public link. Point out
  a mismatch between the requested and saved audience. Keep the current
  publication sequence and document the separate service issue.
- Distinguish a failed friend lookup from an empty result. Keep a failed
  cafe addition in view. Show the role and keep an invitation pending
  even if the person closes the picker.
- Protect a pending public comment. Keep it on failure. Explain when the
  list needs to refresh after a confirmed post or deletion. Reload only
  reads the list. Keep the existing Follow, Copy and Want to Try requests.
- Keep list names and note limits visible while typing. Explain the
  audience before Save and protect the submitted values while waiting.
  On a failed public creation, suggest checking Saved for a private copy.
  Keep ownership confirmation and show the full error on a failed transfer.
- Explain when a sip edit applies only to this device. Separate the
  caption from the private note, explain a missing caption and keep
  the draft available after a failed edit. Prevent a second Save while
  either editor is waiting for a response.
- Let audience and distance selections use the full row at large text
  sizes. Keep the chosen Favorite Spot description at the same height
  and show the complete subject of a safety appeal.
- Give native toolbar actions a full touch area. Check Cancel from account
  verification and profile editing, Save from sip editing and Done with
  the keyboard visible in the system share sheet. Exercise the installed
  small and medium widgets on the SE Home Screen.
- Match loading placeholders to the new reading order. Expose a single
  accessibility status per loading section. Let recovery text scale and
  keep Retry reachable. Move the tap area into the Home disclosure labels.
- Verify a Cafe draft with three photos through a simulated sign-in
  interruption and a separate failed save. Confirm the cover, caption,
  audience and private raw note after both relaunches.
- Label private Home makes in Journal. Open the saved make in the Home
  library and keep the unavailable state separate from draft recovery.
  Let the title, privacy label and date wrap independently.
- Identify a draft that also appears in Journal for the same owner.
  Verify fresh Add, explicit resume, two drinks at one cafe and a repeated
  local save after a force quit. Check the draft across all iPad orientations.
- Show complete report and appeal choices, who can see the reason and
  when a case stays open. Keep the owner’s request and the keyboard
  controls accessible at large text sizes.
- Name the Cafe shortcut on the small widget. Share the app palette with
  both extension targets. Identify a queued cafe request separately from
  an imported place. Keep the list, Want to Try choice and private note
  available when the local request fails. Explain deferred list recovery.
  Wrap the full query at accessibility sizes and keep the native Search
  key when editing.
- Reserve space for the dock, session notice and Saved undo action.
  Make the full session explanation available at large sizes. Keep
  retracted Feed filters out of the accessibility tree. Give Journal
  artwork and cafe links distinct labels.
- Separate Home setup, optional measurements and private completion.
  Keep the selected entry current when logging a make. Make recipe
  versions, comparison values and the audience after posting readable.
  Reserve space above the keyboard for full fields and show one dismissal
  action in a nested form. Keep validation in view, including during
  recipe corrections and private make retries.
- Keep Weekly Pour chapter controls clear of the story. Let long drink
  names and dates wrap. Separate photo retry from turning a caption over.
  Put the private-count switch before the share preview and keep it off
  each time the preview opens.
- Move Archive bookmarks off the score and show pending and failed updates.
  Preserve confirmed filter membership during a write. Distinguish a search
  miss from an empty Journal. Add the original place to On This Sip.
  Explain private contributions before sharing a reflection.
- Reflow profile names, stats and Favorite Spots with large text. Put photo
  and public spot consequences next to their controls. Show the active share
  format, identify the public profile preview and add Done to profile link
  sheets. Keep the selected option in view in horizontally scrolling controls.
  Clarify the separate Taste Passport audience.
- Keep the page scrollable when a drag starts on an empty-state Mugsy.
  Disable gaze tracking when Reduce Motion is enabled.
- Give People requests two distinct actions, show suggestion reasons in full
  and separate private invite links from public profile sharing. Move Activity
  times below the message, keep unread markers and enlarge retry actions.
- Group account, privacy, safety and help choices in Settings. Explain
  historical Friends posts and the scope of profile changes. Separate
  unavailable choices from Off and local work from cloud freshness.
- Put export contents and deletion consequences before their actions.
  Keep report, edit and appeal controls accessible with large text and the
  keyboard. Preserve both notification switches and the reminder routes.
- Replace the first-launch image buttons with eight live pages, a readable
  audience explanation and explicit account choices. Keep the extra signed-in
  tour behind its existing Debug gate.
- Bring sign-in options and recovery actions forward, show the normalized
  username during setup and explain the guest merge before any account action.
- Leave the selected Map pin in view while opening a cafe. Reflow search,
  location education, recommendation, friend and cluster content. Keep
  Settings, search, recenter, the ratings key and error recovery reachable
  together after declining location access. Show the first recent cafe
  above the keyboard at large text sizes.
- Separate Saved loading, failure and no results. Give each cafe a distinct
  selection control and keep Undo visible with search. Release the previous
  temporary row when another removal replaces Undo.
- Explain that saving a private cafe note adds the place to Want to Try.
  Keep personal scores visible while the cafe reflection loads. Give list
  invitations distinct actions and explain visibility before saving.
- Move Feed and opened sip text off photos. Keep the same cover crop when
  paging between images. Group the location, date, audience and score with the
  drink and distinguish private notes from captions. Make photo controls
  easier to reach and surface edit failures beside Save.
- Pair the drink and place with a compact photo or Mugsy, keep the personal
  note full width, and distinguish absent, loading and unavailable photos.
  Match the accessible photo area to its visible crop and announce one
  state even when a thumbnail can only fit a symbol.
- Bring the caption, audience and raw note controls forward in review. Show
  saving, retry, finishing and confirmed states in the existing workflow.
- Give Home setup, the compact dock and draft actions larger touch targets.
  Keep each inactive tab out of the accessibility tree. Put the recovery
  actions below the status and keep Finish separate from Retry.
  [Design decisions and limits](audits/native-redesign-2026-12-12/README.md).
- Add repeatable local comparisons for matching sips with a photo, no photo,
  unavailable media and longer text. Follow a failed Cafe save through relaunch,
  audience verification, retry and retrieval.
- Cover Saved load failure separately from an empty library and exercise the
  current Home Quick log path in the accessibility audit.

## 2026-11-30 — Cafe summary authority repair deployed

- Reproduce the production cafe-summary RPC's authenticated 42501 failure with
  a read-only empty-input invocation and a focused hermetic RED contract.
- Apply the separately approved forward repair `20261130220038`, restoring trusted authority,
  catalog admission and both viewer filters. Preserve the public RPC, owner,
  existing grants, private-helper denial and stored data.
- Verify 37 focused checks, required CI, canonical live definition, successful
  authenticated permission probe and unchanged fingerprints for 26 protected
  relations. [The deployment record](audits/cafe-summary-authority-2026-11-30/README.md)
  preserves the initial proposal and authorization; iOS/TestFlight acceptance
  remains separate.

## 2026-11-30 — Smart Mugsy reminder bank and occasion selection

- Add 500 authored logging reminders and retain eight reflection messages in a
  versioned shared catalog, with matching approved Mugsy poses and per-message
  novelty metadata. Keep the legacy catalog compatible.
- Add ten sourced occasions with region/date eligibility and end-of-local-day
  expiry. Occasion copy replaces an eligible logging invitation and shares the
  two-per-rolling-week logging/nearby ceiling and existing inactivity sunset.
- Add capability-two registration, server copy allowlisting, persisted selection,
  longer logging-copy/angle cooldowns and safe native enrichment fallback.
- Provide a development-only bank/calendar Studio for review on Simulator and the
  owner's iPhone. Keep the existing two notification switches and shadow gate.
- Deploy `20261130195351_mugsy_smart_copy_v2` and deliver-mugsy v4 in SHADOW.
  Install/launch development 0.5.3 (27) in place with the Studio open; preserve
  all 52 app-support files and existing consent.
- [Current contracts and evidence](MUGSY_SMART_REMINDERS.md) separate source,
  disposable verification, deployment, installation and owner acceptance.


## 2026-11-30 — Centered Mugsy and rich themed pushes

- Center Activity artwork against the complete message height and share its
  approved family mapping with the copy registry and push extension.
- Add versioned rich artwork to Mugsy and legacy reflection pushes with complete
  thumbnail framing, original routes and quiet text fallback for older clients.
- Add a private, service-only, single-use internal owner preview with exact-device
  binding, real attention accounting, conservative provider recovery and separate
  diagnostic reporting. Global shadow mode and ongoing consent remain separate.
- Deploy hosted migration `20261130184337` and the source-matched rich workers;
  install/launch **0.5.3 (26)** in place with all 52 app-support files preserved.
  One requested owner test is APNs-accepted with genuine history; the owner
  confirmed the artwork and intended Log a Sip tap destination. [Native review](design/mugsy-rich-push-2026-11-30/README.md).


## 2026-11-30 — Compact themed Mugsy reminders

- Give reminder families distinct approved Mugsy looks in Activity, including
  celebration, journal, heart, guide, cozy, camera, builder, wave and map poses.
- Match the social avatar's 44-point slot using complete alpha-registered artwork,
  and remove the visible author subline to keep reminder rows compact. Preserve
  source context for VoiceOver and existing catalog framing elsewhere.
- Add a fictional anniversary to the native Activity preview. No notification
  delivery, preference, destination or backend contract changes.
- Verify the [native themed preview](design/activity-mugsy-themes-2026-11-30/README.md),
  Debug compiles and fast static checks. Install/launch development **0.5.3 (25)**
  on the owner's iPhone in place; all 52 app-support files remain byte-identical.


## 2026-11-30 — Activity reminder inbox and Mugsy refresh

- Include real Mugsy and legacy reflection notifications in the existing bell's
  chronological Activity list, with approved artwork, stable deduplication,
  independent read receipts and precise authorized destinations. Preserve the
  two notification switches and original shadow rollout.
- Correct the legacy read-count mismatch, stale bell reopen, read/refresh races,
  account round trips, pagination ties and quiet foreground inbox updates.
- Replace competing refresh presentations with one reserved Mugsy sequence,
  explicit success/cancellation states and static Reduce Motion poses.
- Keep inbox/composer attribution separate from push taps. Deploy migration
  `20261130164127_activity_reminder_inbox_v1` and install/launch development
  **0.5.3 (24)** in place on the owner's iPhone with existing data preserved.
  Passing contracts, native journeys and remaining hardware acceptance are
  separately recorded in [Notification system](NOTIFICATION_SYSTEM.md),
  [Mugsy reminders](MUGSY_REMINDERS.md) and the
  [native gallery](design/activity-inbox-2026-11-30/index.html).


## 2026-11-30 — Two notification switches in Settings

- Replace the advanced notification screens with Reminders and Friend activity
  inline in existing Settings. Keep timing, the three-per-week optional ceiling,
  quiet hours, fatigue protection and owner-bound destinations automatic. The
  Activity education link opens these same controls instead of a separate OS-only
  setup flow.
- Add atomic owner-bound group reads/writes with revision checks and idempotent
  requests. One group never changes the other; Friend activity OFF preserves
  Reminders. Only an explicit Reminders ON action opts into the whole bundle.
- Deploy the group RPCs as `20261130145939_notification_groups_v1`; preserve
  existing member choices and the original SHADOW clock. Fresh legacy reads
  default push OFF so startup cannot silently opt people into Friend activity.
- Preserve legacy reflection consent without automatically enabling Mugsy logging.
  Nearby keeps its existing location opt-in and shared-permit requirement.
- Preserve the nine November 25 native captures as superseded historical evidence.
  Correct the hardware blocker: Apple LocalAuthentication still blocked the
  pause runner after unlock; manual Save/Light/relaunch evidence remains valid.
- [Current contracts and rollout boundaries](MUGSY_REMINDERS.md) distinguish this
  implemented controls, deployed RPCs and hardware acceptance. The existing
  backend remains in SHADOW; this change does not authorize pilot/live sending.

## 2026-11-25 — Mugsy backend rollout

- Deploy the reviewed Mugsy schema under its actual production migration version,
  retaining byte-identical SQL and matching both disposable fixtures.
- Start the seven-day shadow window November 25 at 2:38 PM Eastern; the first
  authenticated execution and automatic five-minute tick return zero sends.
  The earliest review is December 2 at 2:38 PM Eastern, with no automatic launch.
- Fix hosted named-key resolution before enabling the shadow worker, reusing the
  existing key helper while preserving the explicit delivery-key preference.
- Record [deployment checks and observation gates](MUGSY_REMINDERS.md#backend-rollout--november-25).
  New engagement delivery and TestFlight remain separate explicit gates.

## 2026-11-25 — Mugsy reminders and shared attention policy

- Add a separately consented Mugsy reminder experience, calm native notification
  controls, a shared optional-notification budget, precise owner-bound destinations,
  and approved static Mugsy notification artwork with text fallback.
- Count durable private Home memories and canonical sips without counting drafts,
  failed saves or later publication twice. Keep private content out of reminder
  scheduling and analytics properties.
- Add a default-off/shadow-ready backend, account-level reservations, lifecycle
  eligibility, grouped casual Activity and coordinated nearby permits. Preserve
  direct social alerts and the authoritative unread Activity badge.
- Keep in-app Mugsy cards inline in Journal so they scroll with memories and
  preserve Feed headers. Revalidate cached Nearby permits after pauses, opt-outs,
  operator shutdowns and device changes without duplicating their budget charge.
- [Contracts, verification, and rollout gates](MUGSY_REMINDERS.md) distinguish source
  implementation from backend deployment, APNs receipt, owner acceptance, and
  TestFlight. No production engagement launch is authorized by this change.

## 2026-11-24 — The Weekly Pour

- Implement the October 31 Week in review direction as a native Journal story,
  using the current Mugsy pose catalog, actual remembered sips, adaptive chapters,
  a reversible saved caption, archive browsing and quiet/one-sip alternatives.
- Read completed, owner-bound weeks directly with pagination. Include durably
  saved private Home attempts without double counting published memories; keep
  stale requests and account changes from exposing another story.
- Add an explicit aggregate-only share preview. Private memories are excluded
  by default, inclusion is a deliberate choice, and captions, notes, locations,
  identity and photos never enter the exported card.
- Record the [implementation plan, contracts and verification](WEEKLY_POUR.md).
  No backend deployment, notification send/schedule or TestFlight action is part
  of this change. Device installation and owner acceptance remain separate.

## 2026-11-24 — Fresh task sources and marketing repository routing

- Add a startup helper that checks the expected Git source, fetches current
  main, and allows only a clean fast-forward. Preserve dirty working files,
  unpublished/divergent history and held feature branches instead of resetting
  them to satisfy the check.
- Route website, SEO/GEO, public web routes and product-email tasks to the
  separate marketing repository. Require the exact refreshed source commit for
  new feature workspaces and retain the app brand authority.
- Add disposable Git regression contracts to the fast repository checks. This
  updates development operations without changing app, site or email behavior.

## 2026-11-24 — Protected repository workflow and safe cleanup

- Protect `main`, including administrators, with the PR path, required current
  `Static checks`, resolved review conversations, and blocked force pushes/deletion.
  Enable automatic source-branch deletion after completed merges.
- Keep new independent work on current-main feature worktrees and preserve the
  unfinished Home/polish dependency stack. Require verified recovery copies
  before removing old refs or checkouts; account for squash merges.
- Reconcile the main-branch verification guidance with the current risk-based
  policy and preserve the existing brand checks. This changes repository
  operations and documentation, without changing app or release acceptance.

## 2026-11-24 — Realistic imagery and controlled Mugsy pose library

- Replace the current drink, latte, cafe, orange hero, and citrus detail imagery
  with five photographic-style scenes created using OpenAI's built-in image
  engine. Preserve existing native asset references, including both hero aliases.
- Add 18 generated Mugsy poses and matching typed SwiftUI configurations, six
  code-native accessory types, a barista apron, and two arm articulations. Existing
  scene families consume the same catalog. Mugsy Studio exposes artwork/native views.
- Freeze the original identity master, preserve historical pose sources, and
  lock seven native core shapes. Check reviewed hashes, true alpha, clear margins,
  native mappings, and source-bound preview renders under the
  [Mugsy identity contract](brand/identity/README.md).
- Advance the brand kit to 1.1.0, show generated artwork and native previews,
  record complete prompts/provenance, and retire outdated baked onboarding panels
  from the current kit. Native baked onboarding resources remain historical
  resources; this change does not rewrite authentication or tour navigation.
- [Verification and boundaries](brand/VERIFICATION.md) distinguish source and
  local evidence from device, TestFlight, and marketing-production acceptance.

## 2026-11-24 — App-derived Mugshot brand authority

- Establish the [Mugshot brand kit](brand/README.md) as the single identity
  reference for app, web, email, and social work. Preserve original native
  artwork and source copy; extract exact colors, spacing, radii, shadows, and
  base motion into checked CSS/JSON exports and Adobe/RGB swatches.
- Add a local visual brand book, asset/source provenance manifests, accessible
  color-pair guidance, typography and voice rules, editable reference templates,
  and version/change governance. Add deterministic source/export drift checks.
- Record the [marketing-source drift and adoption handoff](brand/WEBSITE_HANDOFF.md).
  This change publishes the kit; it does not migrate the production website,
  change native behavior, deploy backend infrastructure, or alter release state.


## 2026-11-16 — GitHub repository checks

- Run committed diff and repository checks in GitHub Actions on pull requests
  and pushes to `main`. Check documentation impact against the actual PR base
  so changes from a parent draft cannot satisfy a child PR's documentation requirement.
  [Documentation policy](DOCUMENTATION_POLICY.md#verification).

## 2026-10-30 — Cafe verification 503 diagnosis and recovery

- Fixed rejection of valid Apple Maps postal addresses containing line breaks
  inside a `formattedAddressLines` entry. Normalize CR/LF boundaries to comma
  separators while retaining raw length, unsafe-character, place-ID and
  coordinate validation. The live provider-only check reproduced this exact
  response shape without creating a cafe or sip or touching photos.
- Added privacy-safe failure-stage diagnostics to `verify-cafe`. Provider HTTP
  failures retain only the operation and numeric status; no credentials, actor
  identifiers, place IDs, provider bodies or raw exceptions enter logs/responses.
- The existing authentication, live-account check, rate limit and verified-only
  catalog write remain unchanged. No schema, Storage or app build change.
- Nine focused Deno tests pass, including RED/GREEN reproduction of the address
  rejection and unsafe-character boundaries. Production version 17 passes the
  live provider-only check; original-draft recovery is blocked by the unavailable
  iPhone connection. Deployment and acceptance are tracked in
  the [service incident record](audits/CAFE_VERIFICATION_503_2026-10-30.md).


## 2026-10-23 — Interrupted photo publication repair

- Correlated the owner's failed cafe post across PostHog, production request
  logs, its private visit row, Storage objects, and the connected development
  app's protected outbox. A cafe-session request timed out; recovery uploaded
  only two of three photos before inactivity. Publication was not complete.
- Added durable per-photo acknowledgements for both composer and automatic
  recovery. Retry keeps successful objects, resumes unfinished paths, preserves
  poster/order, and rejects receipts from a different account or media plan.
- Added bounded HTTP requests and a finite iOS background execution lease for
  publication. Brief inactivity no longer cancels an in-flight recovery;
  expiration and account cancellation still protect the remaining outbox.
- Verification and delivery status are tracked in the
  [incident audit](audits/UPLOAD_PUBLICATION_INCIDENT_2026-10-23.md).

## 2026-09-29 — One-time National Coffee Day alpha push

- Sent the approved Mugsy greeting once to each of six active production iOS
  devices with push enabled; APNs accepted all six requests. The alert expires
  at midnight Eastern and carries no composer route. The owner's later
  lock-screen screenshot confirms display on one production iPhone; display on
  the other five devices and tap behavior were not observed.
- Used a guarded, temporary Edge sender with exact copy, date and recipient
  checks. Its source is archived under `supabase/one-off/`; the live function
  and two temporary secrets were deleted after the send. No app build, migration,
  Activity event, or durable campaign channel was introduced.

## 2026-09-28 — Shared profile with an unlocated cafe

- Diagnosed a profile load failure after KatMet published a Mugshot. The v4
  profile and sip RPCs returned HTTP 200, and the account and post passed
  screening. Her top cafe had null coordinates, which the shipped iOS model
  could not decode, causing the whole profile screen to show an error.
- Added a forward v4 projection compatibility migration that omits only
  coordinate-free entries from the optional `top_cafes` summary for existing
  clients. The cafe, post, stats, and dedicated profile cafe list remain
  available. Updated the iOS model to accept missing coordinates and added
  focused backend and decoding regressions.
- The focused hermetic database regression, native profile decoder test on the
  iOS 27 Simulator, isolated generic Debug compile, SQL parse, and
  documentation check pass. Two older profile-share copy assertions and the
  existing weekly-reminder contract fail in broader suites. The data-less QA
  branch passed 66/66 hosted SQL contracts with no active schedules and was
  deleted. After a completed physical backup and an exact one-migration dry
  run, the migration was deployed to production (183 migrations). KatMet's
  authenticated profile now returns one public Mugshot and one cafe in stats,
  with the unlocated optional top-cafe summary omitted. Auth, profile, cafe,
  visit, and Storage counts and ID fingerprints matched the predeploy baseline.
  No TestFlight build was uploaded or physically accepted.

## 2026-09-25 — Backend trust gate and deletion receipt repair

- Repaired a completed deletion's final HTTP 503 acknowledgement with forward
  migration `20260925200700_fix_account_deletion_ack_retention.sql`. Added a
  focused hermetic regression and hosted repeated-acknowledgement coverage.
- All 66 hosted SQL contracts and disposable Auth, Data API, Storage, People,
  publication, export and deletion journeys passed on data-less QA branches.
  Both paid branches were deleted.
- Deployed the reviewed migration after a completed physical backup and exact
  dry run. Production is at 182 migrations with protected content counts and
  fingerprints unchanged. The affected publication account has one later
  completed Friends post with linked media and correct friend access. The
  owner believes it was the protected Retry; telemetry cannot prove that
  provenance independently. The backend gate is accepted with this limit.

## 2026-09-24 — Cafe publication recovery repaired

- Diagnosed a real TestFlight build-8 publication failure from PostHog and
  Supabase evidence. Fourteen protected retries failed at cafe creation, and
  the database logged row-level-security rejection for `public.cafes`; no visit
  row or Storage object was created, so the local frozen submission remains the
  only authority for the unfinished Mugshot.
- Added forward migration `20260924153000_repair_cafe_insert_returning.sql`.
  It creates the private cafe-admission receipt before the cafe row is returned,
  defers only that receipt's foreign-key check until statement completion, and
  makes the existing authorization helper observe the same-statement receipt.
  Catalog visibility and live-account insert rules are unchanged.
- Added regression coverage for the exact PostgREST `INSERT ... RETURNING`
  shape and for cross-account invisibility of an unverified cafe. The focused
  hermetic PostgreSQL check passes.
- All 66 hosted SQL contracts passed on a disposable branch aligned at all 181
  repository migrations. A completed production physical backup preceded the
  release. Production advanced from 180 to 181 migrations with user, cafe,
  admission, visit, Storage-object, and bucket-visibility evidence unchanged.
- A rolled-back production check using the affected account's authorization
  context completed the exact cafe `INSERT ... RETURNING` path and left no test
  row. The paid QA branch was deleted after acceptance. TestFlight 0.5.3 (8) is
  unchanged; the protected build-8 submission can now finish through Retry.

## 2026-09-18 — Home Sip V3 unified composer

- Replaced central Add > Log a Sip > Home's separate Home destination with a
  setup-first Home experience inside the existing full-screen composer. The
  default path is Setup → optional Make → Capture → Reflection → Saved; the
  visible Already made it shortcut remains a two-surface quick log.
- Reused the production Sip score, criteria, importance, Mugsy, flavor, private
  note, Review Mugshot, publishing recovery, and completion surfaces. Added
  optional make-again intent and next-time notes without adding a maker or
  technique score.
- Added a full preparation registry spanning coffee, matcha, hojicha, tea,
  components, complete drinks, and custom methods, with progressive defaults and
  a consistent family of native Mugshot vector icons.
- Added durable method-aware preparation, linked-component readiness, cold-brew
  timing/reminders, optional actual-versus-target capture, resumable sessions,
  private-save-first results, clean repeat behavior, comparison/history routes,
  save-as-recipe, and optional immutable recipe updates after saving.
- Standardized sharing on the existing Review Mugshot flow. Attachments are
  explicit exact versions with Full details, Name only, or Do not attach;
  audience consent is required before exposing private instructions and linked
  component instructions never publish recursively.
- Added additive reflection/custom-actual fields to the existing versioned Home
  workspace, account-change save fences, enum-only funnel analytics, a separate
  data-preserving Home Sip V3 route flag, focused model/UI coverage, and
  version-controlled decision and 50-screen flow evidence.
- Verified current-runtime compatibility on a clean iPhone 17 Pro Simulator
  running iOS 27.0: all 30 focused Home workspace tests passed, central Home
  opened setup-first inside Log a Sip, and Quick Log completed both input
  surfaces through an unrated, photo-free private save. iOS 26.3 is not used as
  a fallback for this candidate.
- No destructive migration, speculative backfill, Supabase deployment,
  production-data mutation, TestFlight upload, or App Store action occurred.

## 2026-09-17 — Algorithm-first People hub redesign

- Rebuilt Find your people around the selected Option 1 hierarchy: incoming
  requests first, three compact invite/share/QR actions, horizontal explainable
  suggestions, then the complete friends and sent-request lists. Removed the
  normal invite-code field while preserving invitation-link routing.
- Changed Contacts from email account matching to a one-person private
  invitation. The selected phone number stays on the iPhone, is never uploaded
  to Mugshot, and is passed only to the native Messages composer; nothing sends
  until the user taps Send.
- Added `people_v2` suggestions from visible shared Mugshots, mutual friends,
  recent visible likes/comments/reactions in either direction, and shared cafe
  lists. Missing preference rows now default suggestions and mutual explanations
  on, while an explicit opt-out still removes the actor or candidate.
- Added focused reason/analytics tests and a hermetic PostgreSQL contract for
  default-on suggestions, interaction ranking, candidate opt-out, and the
  unchanged caller-bound privacy boundary. The additive migration was applied to
  production after a one-migration dry run and pre-change fingerprint; existing
  user, request, and friend-edge counts were unchanged, and the live function
  returned `people_v2` suggestions. The exact source built, installed, and
  launched as `co.mugshot.app.dev` on Joe's connected iPhone; hands-on People
  interaction remains separate. TestFlight is unchanged.

## 2026-09-17 — Central Home entry reopened for device QA

- Removed the temporary source gate that routed central Add > Log a Sip > Home
  to the build-8 under-construction placeholder. The Home choice now opens the
  unified two-surface Home quick log, while Journal > Home continues to open the
  full My makes / Recipes workspace.
- Replaced the placeholder UI assertion with central-entry coverage for the real
  quick-log destination and relabeled the retired V3 Home-composer checks as
  superseded by the unified Home journey suite.
- This source change does not alter the already-distributed TestFlight 0.5.3 (8),
  deploy a backend migration, or change production data. Signed-device QA of the
  enabled development candidate compiled, installed, and launched as
  `co.mugshot.app.dev` on Joe's iPhone; hands-on acceptance is the current gate
  before any separately authorized TestFlight replacement.

## 2026-09-17 — People discovery implementation

- Replaced the Feed/Profile People entry points with a concrete People hub that
  combines improved name, handle, and profile-link search; incoming requests;
  friends; sent requests; privacy-filtered suggestions; and actionable empty,
  loading, retry, offline, and relationship states.
- Added selected-contact discovery through the iOS contact picker with explicit
  education and review, transient email matching, per-request item keys, a
  32-KB/50-contact/200-address boundary, HMAC lookup, opt-in verified-email
  enrollment, abuse budgets, no-store responses, and no full address-book upload.
- Added canonical profile links, native sharing, QR presentation, durable
  invitation links and codes, install/auth recovery, a first-week activation
  prompt, and live Friends and Discoverability preferences.
- Added additive private Supabase contracts for preferences, protected discovery
  identifiers, suppression, versioned invite keys, invitation lifecycle,
  relationship attribution, prompt state, and bounded action/contact budgets.
  Added the `match-selected-contacts-v1` and public invitation Edge Functions.
- Added typed, coarse People analytics with count buckets and no search text,
  contact identifiers, invitation secrets, or social IDs; updated the privacy
  manifest and ready-to-use in-product copy.
- Added a hermetic PostgreSQL execution contract for capability-off rollout,
  preference opt-in, protected identifier enrollment, search, invitation
  creation/resolution, attributed request acceptance, and caller privileges.
- Hardened the contact-matching Edge kill switch so a missing or malformed
  `PEOPLE_DISCOVERY_ENABLED` value fails closed; only the exact value `true`
  permits identifier enrollment or matching.
- Corrected the hosted People contract's private-table loop to avoid a
  PL/pgSQL `table_name` ambiguity exposed by the disposable Supabase branch.
- Added covering indexes for the People suppression-candidate and
  request-attribution invitation foreign keys identified by the hosted
  performance advisor.
- Added a disposable-branch hosted People harness covering real Auth and Edge
  transport, enrollment/matching, opt-out deletion, block filtering,
  invitation resolution/revocation/expiry, no-store responses, and rollback.
- Locally verified with the 13-check full-static gate, the focused People route
  and analytics tests on iOS 27 Simulator, and a fixture runtime review of the
  hub, Contacts education, and native selected-contact picker.
- Verified the backend with 12 local checks, all 66 hosted SQL contracts, and a
  disposable-branch real Auth/Edge run covering matching, opt-out, blocks,
  invitations, expiry, revocation, no-store responses, and rollback. The paid
  branch was deleted after acceptance and only the production branch remains.
- Production advanced from 177 to the repository-aligned 179-migration head,
  with today's completed physical backup and unchanged protected user, visit,
  friend, request, Auth, Storage-object, and bucket fingerprints. Both People
  Edge Functions are active at version 3 with their import maps, the dedicated
  HMAC and route secrets are configured, and all four reversible capabilities
  are enabled.
- Relaunched the signed development app on Joe's connected iPhone and verified
  the authenticated Feed renders against the production-configured backend.
  Physical interaction with the new People journeys and replacement TestFlight
  acceptance remain separate; no TestFlight build changed.

## 2026-09-17 — People discovery implementation plan

- Specified Contacts plus all six approved discovery improvements: profile links
  and QR, mutual suggestions, shared-context suggestions, install/auth invitation
  recovery, first-week prompting, and useful search dead ends.
- Defined seven screens, relationship/error states, proposed versioned backend
  contracts, verified-email opt-in, retention and privacy copy, analytics events,
  release phases and acceptance criteria. Linked the roadmap and analytics plan.
- Planning only: no application, backend, production, or distribution change.

## 2026-09-17 — Home and Recipes continuity repair

- Repaired Home navigation so Journal, app-shortcut, recipe, preparation,
  reflection, saved-attempt, and sharing routes use the native Home workspace
  with explicit exit behavior. A pristine Home/Recipe selection no longer
  manufactures a generic Sip draft alongside the Home draft.
- Added a durable preparation lifecycle from preparing through reflection and
  saved state. Finishing a session now atomically preserves its attempt draft,
  stops its reminder, prevents stale preparation from overwriting reflection,
  and leaves cold-brew elapsed time unknown unless the user records it.
- Added keep/discard handling for unfinished makes, unreferenced-photo cleanup,
  archived-recipe restoration, meaningful-draft filtering, debounced editor and
  quick-log persistence, off-main photo processing, and recoverable conflict
  fetching when the first remote conflict read fails.
- Corrected ratio/yield switching, pod actionability, pour-over default-step
  replacement, immersion/French press steep fields, human-readable durations,
  method-relevant field customization, and complete target/custom-field guidance.
- Preserved external saved-recipe identity during quick logging, connected the
  Brew Saved Recipe shortcut to native recipes, recorded complete actuals and
  version details, and required confirmation before replacing entered setup.
- Added unposted private Home makes to the combined Journal without duplicating
  known published entries, retained protected shared-recipe batch readiness
  without copying instructions, and included Home recipes/makes in the existing
  explicit guest-to-account merge.
- Removed invented photo fallback media from Home posts. Publication drafts now
  remain linked to their private attempt with draft/posting/published/failed
  state, missing local photos block sharing or synchronization explicitly, and a
  protected failed publication keeps its retry action available.
- The changes are additive inside the existing versioned workspace JSON; no
  Supabase schema, migration, RLS, production data, environment, or deployment
  changed. The later 2026-09-17 amendment above reopens central Add > Home in
  current source for owner device QA.

## 2026-09-16 — TestFlight 0.5.3 (8) battery patch

- Prepared build 8 on marketing version 0.5.3 to replace affected TestFlight
  build 7. The candidate contains the continuous-location lifecycle remediation,
  the Home/Supabase recovery-loop fix, and Release-safe no-op diagnostics.
- Restored regular-weight published captions in Feed and post detail, including
  matching regular font metrics for the two-line truncation calculation.
- Replaced the central Add > Log a Sip > Home entry with a temporary **Home is
  under construction** placeholder and a direct return to cafe logging. Existing
  Home/Recipes data, Journal browsing, and non-central saved-attempt flows remain
  intact.
- Restored the personal Map legend title from **Your Mugshot averages** to
  **Your ratings**.
- Incremented every app, test, widget, and share-extension build setting from 7
  to 8 without changing marketing version 0.5.3. No Supabase environment, schema,
  production data, analytics configuration, or App Store release changed.
- Passed the focused Simulator Home-placeholder and Map-copy journeys, all seven
  caption presentation-policy tests, the repository full-static gate, and the
  signed connected-iPhone build/install/launch gate.
- Archived and exported the signed production build, then uploaded it through
  Xcode Organizer at 4:32 PM EDT. App Store Connect completed processing for
  build record `db5a2bb5-697c-40e6-9617-d8ba48825167` and records build 8 as
  `Testing` for Mugshot Team and Alpha Friends.
- Published the battery-focused **What to Test** notes with **Automatically
  notify testers** enabled. TestFlight hands-on acceptance remains pending; no
  App Store release was submitted.

## 2026-09-16 — Physical battery diagnostics

- Physical instrumentation immediately found a separate current-source Home
  synchronization defect: battery-remediation commit `038aad5` restarted Home
  recovery unconditionally after every successful pass. The signed development
  build issued 119 Home/Supabase synchronization starts in about 15 seconds with
  no pending operation or photo transfer. This recursion was introduced after
  TestFlight 0.5.3 (7), so it does not explain the original build-7 incident.
- Removed completion-triggered Home recovery rescheduling. Account activation,
  foreground network availability, and a real non-nil pending operation now each
  request one single-flight pass; the store retains its existing race-safe extra
  pass only when a local edit actually arrives during synchronization.
- Added privacy-safe Debug signposts and unified-log events for application
  lifecycle, thermal and Low Power Mode transitions, network availability,
  continuous and one-shot location ownership, nearby-reminder monitoring and
  wakes, visit and Home recovery, Home synchronization, and visit-photo uploads.
- Location delivery and media transfer measurements are accumulated in memory and
  emitted only when work stops. Diagnostics record counts, durations, byte totals,
  authorization states, and outcomes; they never record coordinates, cafe or
  account identifiers, content, filenames, URLs, or error descriptions. Release
  builds compile the recorders to no-ops.
- Added a Debug MetricKit subscriber that retains at most 20 protected local JSON
  payloads in the app container for delayed CPU, wakeup, hang, disk, network, and
  diagnostic evidence. Nothing is uploaded or sent to analytics.
- Gave only the physical-device Debug product and executable the distinct
  `MugshotDiagnostics` name so Instruments can select it unambiguously while the
  production and development bundle identities are installed together. Bundle
  identifiers, extensions, Release packaging, and user data remain unchanged.
- Before/after Power Profiler and Logging captures succeeded on Joe's iPhone 16
  Pro running iOS 27.0. During comparable settled seconds 6–20, sampled CPU fell
  from 1,250 ms, about 8.9% of one core, to 3 ms, about 0.02%; post-launch network
  traffic fell from roughly 115–125 KiB every five to six seconds to zero; and
  Home synchronization fell from continuous passes to one launch pass. Both
  short captures stayed at nominal thermal state. These measurements prove the
  loop and its removal, not a battery-percentage estimate or extended lock-state
  acceptance.
- The generic Debug app/test compile and 17 distinct focused battery/recovery
  tests passed on iOS 27. The optimized Release build passed and contains none of
  the diagnostic event or MetricKit storage strings. The fixed signed
  `co.mugshot.app.dev` candidate is installed and launched on the physical phone.
- Owner physical acceptance passed the first charging and Map-to-lock battery
  arm on that candidate. The displayed battery rose from 37% to 53% while plugged
  in with Mugshot open for ten minutes, then remained at 53% during a 30-minute
  unplugged interval with two minutes on Map followed by lock. This proves the
  reported failure-to-charge symptom did not recur in that arm; it is not yet a
  matched force-quit, temperature, movement, or extended-discharge comparison.
- No Supabase environment, schema, production data, TestFlight build, App Store
  state, or production analytics configuration changed.

## 2026-09-16 — Battery-drain location lifecycle remediation

- Restricted continuous best-accuracy location updates to the active Map owner.
  Permission changes and cafe-search screens now request one bounded location fix,
  inactive scenes and tabs stop Map updates, and manager teardown stops any
  remaining standard updates.
- Kept opt-in nearby reminders while preventing empty or unchanged region plans
  from repeatedly restarting monitoring. Monitoring now stops when Always access
  is unavailable and significant-change monitoring requires at least one eligible
  saved cafe.
- Cancelled visit recovery and Home synchronization when the app becomes inactive.
  Automatic Home synchronization now has one foreground lifecycle owner instead
  of duplicate view-launched tasks. Both paths retain durable local state and
  resume idempotently after activation; Home synchronization treats cancellation
  as lifecycle control instead of a sync failure.
- The Debug app/test compile and all hermetic backend contracts passed. Fifteen
  focused location, reminder, and recovery tests plus the permitted-location
  repeated-tab Simulator test passed on iOS 27. A 30.777-second settled Feed Time
  Profiler capture recorded five 1 ms running samples, approximately 0.016% of one
  core. This is Simulator evidence, not physical-device energy proof.
- The signed `co.mugshot.app.dev` candidate built and installed on Joe's iPhone 16
  Pro. Launch and physical Power Profiler acceptance were blocked because the phone
  was locked. TestFlight 0.5.3 (7) remains affected and distribution remains held;
  no Supabase environment, production data, TestFlight build, or App Store state
  changed.

## 2026-09-16 — Battery, thermal, and runtime release audit

- Audited both installed 0.5.3 (7) identities, current source, historical device
  diagnostics, runtime CPU, memory ownership, background behavior, permission-backed
  services, media, networking, recovery, SwiftUI animation, analytics, widgets,
  extensions, and pinned SDK behavior.
- Confirmed a release-blocking location lifecycle defect shared by TestFlight build
  7 and current source: multiple best-accuracy location managers can start without
  complete screen/scene ownership or cancellation. Historical physical snapshots
  correlate sustained Mugshot CPU with much larger `locationd` CPU, while the active
  dev installation had nearby reminders enabled.
- Held further distribution pending a focused location fix and physical
  background/locked A/B validation. No app code, backend, production data,
  TestFlight build, or App Store state changed. See the
  [dated audit](audits/BATTERY_THERMAL_RUNTIME_AUDIT_2026-09-16.md).

## 2026-09-16 — Home and Recipes production activation

- Waited for the fresh scheduled physical backup to finish, captured a read-only
  preservation baseline, and used the pinned Supabase CLI dry run to prove that
  production was exactly two migrations behind the repository.
- Deployed `20260915212702_home_recipe_workspace.sql` and
  `20260916020417_home_recipe_http_conflicts.sql`. Production now matches all 177
  repository migrations. Auth-user, visit, recipe, and Storage counts; visit and
  recipe fingerprints; and bucket visibility values were unchanged.
- Verified the new owner workspace and private recipe/attachment tables began
  empty with RLS enabled; anonymous RPC execution is denied, authenticated owner
  execution is granted, and concurrency conflicts return HTTP 409.
- Enabled `MugshotRoadmap.homeRecipes.v1` by default while preserving an explicit
  stored `false` as a rollback override that does not delete saved data. All 22
  focused Home tests passed, including the activation/rollback contract.
- Built, installed, and launched the signed production-connected Debug candidate
  on Joe's iPhone 16 Pro; the app process remained running and its foreground
  screen was captured. Hands-on acceptance remains separate; no archive,
  TestFlight upload, testing-group change, or App Store action occurred.

## 2026-09-15 — Native Home and Recipes implementation complete (flag off)

- Completed the find/create → save → make or quick-log → reflect → improve →
  optionally share loop in native source. Home now has persistent My makes and
  Recipes collections, usuals, active batches/drafts, intentional empty states,
  two-surface optional-feedback logging, saved-entry actions, comparisons,
  next-time notes, repeat clearing, Save as recipe, and immutable history.
- Replaced the dense generic creation form with Coffee, Component, Complete drink,
  and Blank starting templates plus progressive optional sections. Added
  method-aware defaults, user-tag filters, and searchable/previewable exact-version
  recipe linking while preserving a single flexible underlying model.
- Completed espresso calculation, mixed-water guided pour-over, resumable cold
  brew and serving logs, other-method defaults, linked component readiness,
  quantity scaling, arbitrary custom fields, inspiration links, beans/equipment,
  and source-only recipes. Targets and actuals remain separate and unknown values
  remain unknown.
- Completed unified Feed/Saved recipe routes, attributed adaptations, protected
  no-copy making, private-save-first posting, explicit version attachments,
  audience/rights confirmation, non-recursive linked privacy, and retry-safe
  composer recovery. Private reflections and media paths never enter post payloads.
- Added account-scoped atomic persistence, durable preparation/draft recovery,
  private photo upload receipts and downloads, owner export v4, operation/account
  fences, explicit conflict reconciliation, nested projection allowlists, cycle
  prevention, and immediate HTTP 409 business conflicts.
- All 65 hosted SQL contracts passed on the data-free 177-migration acceptance
  branch. Real isolated Auth/API/Storage acceptance and all 21 focused Home tests
  passed on iOS 26.3. Connected Simulator journeys passed all recipe families,
  guided pour-over, cold-brew relaunch, linked-component preparation, and unrated
  private saving; the linked drink journey also passed at the largest Dynamic Type
  size. The full-static gate passed 12 required checks with one optional parser skip.
- Deleted the synthetic acceptance branch after verification, stopping its hourly
  charge. Production was not migrated, the feature flag remains off, and no
  physical-device or TestFlight acceptance is claimed. See
  [implementation and rollout boundary](HOME_RECIPES_IMPLEMENTATION.md).

## 2026-09-14 — Persistent zoom-adaptive Map pins

- Replaced Map-tab cafe clusters and regional cards with individual travel-pin
  annotations that remain geographically anchored at every zoom level.
- Pin heads interpolate from 7 points at world scale to 30 points at close
  neighborhood scale while retaining a 44-point tap target.
- Rating colors remain stable through zoom. Rating numbers appear only at close
  scale, with hysteresis to prevent flicker near the visibility threshold.
- Map camera changes resize existing annotation views in place rather than
  rebuilding the annotation collection during a pinch. Existing cafe detail
  routing, canonical identity, score meaning, legend, and VoiceOver labels remain.
- Locally verified with the Tier 3 full-static gate (12 passed, zero failed, one
  optional skip), 14 focused Map policy tests, and a Simulator interaction test
  covering neighborhood, city, and world scales plus cafe-detail routing. No
  backend, stored-data, marketing-version, or TestFlight change is involved.
- The verified Debug candidate was built, installed, and launched on Joe's
  connected iPhone for owner testing; physical visual acceptance remains pending.

## 2026-09-14 — Physical-device performance regression follow-up

Owner testing of `62991fa` reported text-input freezes, carousel loss after post
detail, page reset after scrolling, and image disappearance in the app switcher.
Two retrieved iPhone watchdog reports show synchronous UIKit image-pasteboard
probing while opening the keyboard, with negligible app CPU; this is distinct
from network latency. A Simulator stack capture reproduced the blocked system
pasteboard service. Plain-text UIKit configurations did not eliminate the wait
and were removed; standard SwiftUI fields remain. After disabling Simulator clipboard synchronization and restarting the Simulator,
the standard-input response-time test passed in 36.95 seconds for the full journey;
repeated Map focus-to-typing transitions took approximately 0.34 seconds. The
previous run stalled 33–58 seconds at one field. The physical-device freeze remains
unaccepted pending system-service recovery and retesting on that iPhone.

Feed social-state updates retain the complete photo collection, and Feed-owned
page selection survives recycled rows. Authorized images remain visible during
inactive app-switcher transitions until their existing expiry; background,
account changes, access revocation and expiry still hide protected pixels.
Profile header and post requests run concurrently and render before secondary
sections finish. No authorization lifetime has been extended.

The owner confirmed reminder preferences persist after tapping Save. A navigation
bar Save action and unsaved-change message clarify that explicit activation step.
This is a usability adjustment, not a backend persistence repair.

Verification: the Tier 3 full-static gate passed (12 passed, zero failed, optional
pglast skipped); focused photo-selection, photo-metadata and protected-image tests
passed. The bounded keyboard journey passed after Simulator clipboard isolation.
No crash-free physical acceptance or overall loading-speed benchmark is claimed.
No backend migration, TestFlight upload or marketing-version change is involved.

## 2026-09-14 — TestFlight feedback repair and reflection reminders

- Replaced the custom capture screen with Apple's standard still-photo camera,
  while retaining the existing photo-library path, draft ordering and media limits.
- Personal Map pins now average the owner's completed Mugshot scores per canonical
  cafe. Profile maps use individual mint cafe pins without regional aggregation.
- Publication recovery now reconciles each stable visit before resuming, continues
  past isolated failures, pauses on account-wide failures and exposes typed Retry
  and Review states without deleting unrecovered submissions.
- Normalized Instagram handles across setup, editing and link rendering; refreshed
  the owner projection after save. Cafe labels now route by canonical ID, Feed
  supports ordered photo paging, and published captions and structured journal
  headings use the approved emphasis and copy.
- Added explicit On this day and Weekly reflection preferences, account-bound
  destinations, a private scheduled queue, per-installation receipts and generic
  privacy-safe APNs payloads. Production migrations `20260914191634` and
  `20260914204700` plus the `deliver-reflections` worker are deployed. The
  follow-up migration bounds every APNs collapse identifier to the 47-byte
  `reflection:<occurrence UUID>` form. The rollback switch migrated off and
  was enabled only after health checks; zero preferences were delivery-active and
  the queue was empty at activation. The first post-redeploy five-minute dispatch
  returned HTTP 200 with zero enqueued, claimed, sent or failed work.
- Added focused Swift, Edge worker and isolated PGlite contracts plus a consolidated
  Simulator pass for Feed paging/routes, Map semantics, Profile pins, recovery,
  journal presentation and dock stability. Hardware camera, actual APNs receipt
  and replacement-TestFlight acceptance remain separate gates.

## 2026-09-14 — Reaction row polish

Move the full-post reaction breakdown into the action row before Save, retaining
its people-sheet action and adaptive layout. Yummy now uses a coffee mug symbol
in the picker, selected reaction, breakdown and people list. Presentation-only;
reaction values and backend behavior are unchanged. Verification: Tier 1 compile
and documentation check; device installation recorded in the delivery checklist.


## Regression repair candidate — 2026-09-14

Implemented on `codex/regression-repair-reactions`; production migration 171 and
`deliver-activity` are deployed. The dev build is installed and launched on Joe’s
iPhone; owner acceptance remains pending. This candidate retains visited tabs by account,
reuses fresh lists for 60 seconds, caches protected image pixels only in bounded
memory with renewed authorization, restores actor/action Activity and push copy,
adds comment-author navigation and reaction people, removes routine sharing-status
banners from post detail, and makes detail captions larger than journal notes.
No posts, photos, audiences, reaction rows or notification history are rewritten.
See [regression delivery checklist](REGRESSION_REPAIR_STATUS.md) for exact gates.


## 2026-09-14 — Keep restricted-content previews current

Retain the restriction and audit history while updating the review revision when
shared content changes. Private withdrawal retains the original owner for account
deletion cleanup. Focused SQL checks cover current preview and stale revision
invalidation. Production migration count is 170. Both public privacy pages are
updated; the dev build is installed and launched, awaiting owner interaction checks.

## 2026-09-14 — Local text filtering and report-driven moderation

- Replaced external provider execution with transactional blocked-term validation
  on existing shared-content write paths; photos use reports and human review.
- Retired worker scheduling and provider secrets; retained all human decisions,
  appeals, audit evidence, audiences, and existing content. Technical waits receive
  an explicit policy-transition reason. Production is at 169 migrations.
- Added long-press profile hiding and Undo for authored and tagged Mugshots; removed
  the tagged grid ellipsis. Normal taps still open the post.
- Updated native and web privacy/terms disclosures. Local SQL contracts, four
  review-media tests and Debug iPhone compilation passed. No distribution upload.


# Mugshot change log

## 2026-09-14 — Prepare TestFlight 0.5.3 (7)

- Advanced the app, share extension, and widget build number from 6 to 7 while
  keeping the approved 0.5.3 marketing version.
- The exact build-7 candidate compiled, installed, and launched on the booted
  iPhone 16 Pro Simulator and on Joe's connected iPhone. Exact `main` source
  `bead2de` then passed the Release archive gate, uploaded successfully,
  completed App Store Connect processing, and entered `Testing` for Mugshot Team
  and Alpha Friends, including 12 external testers. No App Store release was
  submitted.
- Per owner direction, TestFlight **What to Test** for this and future beta
  builds is `Welcome to Mugshot`.

## 2026-09-14 — Require an explicitly chosen public username

- Added a separate username-confirmation receipt to profile setup. Existing
  accounts that still match the exact collision-safe signup placeholder return
  to setup without any automatic rename; intentional handles remain complete.
- Generated handles no longer prefill the public username field. A setup-state
  failure now offers Retry or Sign out instead of bypassing setup. The server
  rejects an unchanged placeholder from older clients as well.
- Added an optional final setup step for up to three Favorite Spots using the
  existing cafe picker, publication boundary, and privacy copy.
- Production migrations 172–173 are configured. All 18 usernames remained
  unchanged; eight exact generated placeholders now require explicit choice.
- Full-static passed 12/0/1 (the one skip is optional `pglast`). The signed Debug
  build compiled, installed, and launched as `co.mugshot.app.dev` on Joe's
  connected iPhone. No TestFlight upload was performed.

## 2026-09-14 — Moderation and sharing repair (production deployed; recovery complete)

Repair album screening through individual image requests, bounded technical retries,
service diagnostics and distinct moderation queues. Add acknowledged Friends
publication, independent authored/tagged profile hides, pin persistence, broader
named cafe search, audience-labelled Publish, selected reaction icons and Mugsy
profile previews. Preservation and verification evidence: [repair status](REPAIR_SHARING_STATUS.md).


## 2026-09-14

- Staged Sprint 1 on production for the owner's real-account dev test. The
  guarded atomic rollout preserved all 72 original tables and all original
  bucket visibility; historical notification copy is preserved too.
- Restored the encrypted logical backup into isolated PostgreSQL and matched
  all 6,036 rows across 72 typed tables. Production photo inventory remains 331.
- Deployed server functions, enabled no-training-verified screening and founder
  review, published the companion web updates, and installed the production-
  connected dev build on iPhone. TestFlight and final legacy bucket privacy
  cutover remain held. All disposable QA branches are deleted.

- Owner completed physical dev-build testing and requested rollout. Deleted the
  remaining paid QA branch and verified only production remains. Final bucket-privacy
  activation still requires the compatible-reader distribution gate.

- Fixed old-backend profile-photo compatibility with a narrowly scoped missing-API
  fallback; protected-server denials continue to fail closed.
- Added one-time visibility preservation for existing shared revisions while
  screening remains pending. Edits/new content require screening; rejection
  removes preserved visibility. All 64 hosted SQL contracts pass.
- Verified bytes for all 331 production Storage objects in encrypted backup/isolated restore,
  unchanged production fingerprints, and current/protected/atomic-transition
  audience matrices. Cutover changes notification copy in one historical migration;
  the preservation guard detected it and production remains held.

## 2026-09-13

- Added a read-only content-preservation fingerprint guard and a client-first
  compatibility release sequence. Captured production's original-column
  baseline without changing production. The isolated media bridge compiles;
  hardware/distribution and byte/access-preservation gates remain.
- Restricted the reflection SQL fixture to reserved synthetic accounts, fixing
  a failure caused by selecting unrelated QA users. All 63 hosted contracts pass.

- Prepared the owner's full Sprint 1 phone walkthrough on isolated QA with
  preview sharing sites, screening/review and scheduled email cleanup.
  Cafe-list share links now honor the configured public domain, as profiles
  and posts already do. Signed device compile and QA configuration checks
  passed; owner acceptance is pending. No TestFlight upload occurred.

- Physically accepted Private photo posting on iPhone 16 Pro using signed QA
  development build 0.5.3 (6): save and relaunched photo display passed, owner
  bytes were readable, nonowner/anonymous reads were denied, and no Private
  visit screening job was created. Deleted paid QA and verified only main.
  Removed the Sprint 1 heartbeat at the owner's request. No TestFlight upload
  or production rollout occurred.

- The repaired native deletion flow passed on isolated QA: fresh verification,
  preserved progress UI, Auth/profile deletion, completed durable job, clear
  completion message and signed-out relaunch. Apple revocation remains the
  explicitly accepted unverified TestFlight boundary.

- Owner narrowed delivery to TestFlight preparation, explicitly excluding App
  Store review submission. Real Apple revocation remains unverified; the owner
  authorized proceeding without a disposable Apple Account. Recorded that
  limitation and the bounded remaining release checks.

- Fixed Saved Data API permissions on clean replays while preserving owner-only
  access. Two focused SQL contracts and native Save-to-Favorites passed.
- Repaired native deletion capability matching for dedicated worker secrets and
  preserved the deletion sheet during verification/failure. Added focused
  capability regression coverage; all 30 account-lifecycle tests and full-static
  checks pass. Revised deletion runtime acceptance is pending.
- Accepted native Love persistence, profile share-sheet presentation, explicit
  Friends-profile consent controls, and review/status screen loading. Closed
  the paid journey QA branch and verified only main remains.

- Fresh native QA passed all 62 database contracts, signed Simulator sign-in,
  session restoration and profile onboarding. Verified the newly created
  profile's screening, readable route and default Friends-profile exclusion.
  Deleted QA after the Mac locked again. Documented why unsigned compile-only
  artifacts cannot prove Keychain-dependent runtime behavior.

- Closed paid catalog QA and verified that only the main branch remains.
  Staged approved production OpenAI/Maps credentials with screening disabled;
  verified secret digests. Native/provider acceptance and rollout remain open.

- Legacy reflection and comment projections now enforce current screening
  admission, including reply counts. Recipe identity lookup respects the linked
  recipe visibility and screening state. Owner-only criterion extras remain
  available to the owner and are excluded from outward reflection projection.

- Canonical post screening now includes explicitly shared raw notes, visible
  brew/equipment fields and visible criterion names. Reflection edits refresh
  revisions; Private posts and private raw notes remain excluded. Canonical
  criteria omit arbitrary extra keys, and discovery enrichment respects cafe
  admission and screened public evidence. Focused hosted acceptance passes.

- Added a dedicated deletion-worker secret override after live scheduled QA
  exposed a legacy credential mismatch. User authorization is unchanged;
  production activation requires a verified scheduled HTTP response.

- Fixed initial deletion manifest counts for accounts with stored photos. The
  regression contract and live synthetic fresh-login/deletion/recovery flow
  pass, including actual Auth and Storage cleanup and stale-session denial.
  Production rollout remains pending.

- Live QA exposed and fixed missing service-role execution of the existing
  PostgREST session hook. Authenticated cafe verification and synthetic
  screening/reviewer flows now pass through deployed endpoints. User-session
  enforcement is unchanged; production is not yet updated.
- Restored the missing profile website column to reproducible migration history
  and included website text in shared-profile screening. A non-empty hosted
  profile contract passes; actual readable web profiles render on QA.


- Added authenticated server cafe verification for Apple/Google selections,
  service-only admission and rate limits, contextual catalog reads, and guarded
  cafe references. Manual saves remain supported without private-content
  screening. All 156 migrations replayed and all 58 hosted contracts passed;
  four provider/handler tests, native app/test compilation and PWA build pass.
  Production deployment remains pending.
- Updated the isolated lifecycle and Home test harnesses to inspect the current
  superseding security definitions, and fixed the discovery cursor contract to
  use the actual last visible row when fewer than five cafes are available.


- Completed approved Apple Maps identifier and Maps-only key provisioning.
  Stored the private key outside Git with owner-only permissions. Local ES256
  verification and Apple's server-scoped token exchange passed (HTTP 200).
  Cafe verification implementation and production deployment remain pending;
  no user content was sent during the check.

- Replayed all 155 migrations and passed all 57 contracts in one isolated hosted
  run, including analytics recovery. Deleted the paid branch, verified absence,
  and removed its local credential. Production remains unchanged. Reverified
  all three OpenAI model-improvement sharing controls remain Disabled.

- Companion PWA cafe-search functions now omit raw queries, coordinates and
  arbitrary provider/network errors from logs and error responses. Two focused
  handler tests and Deno checks pass. Deployment is pending. Prepared Apple Maps
  identifier/key setup for catalog verification; new access awaits approval.

- Added audited service-only recovery for exhausted analytics cleanup. Stale
  snapshots, reused operation IDs, active work, and verified rows cannot reset
  the queue; original targets and provider evidence remain intact. Focused
  hermetic checks pass. Hosted rehearsal and production deployment are pending.

- Verified PostHog recording is disabled and an authenticated recording query
  from before project creation returns no results, without duration or test-user
  exclusions. This closes the dated recording-inventory gate; provider deletion
  and runtime acceptance remain separate. No recordings were deleted.

- Fixed cafe-list ownership transfers that rolled back when their new screening
  revision hid the response from the former owner. A content-free confirmation
  preserves existing client decoding and exact-epoch retries without approving
  the content. The focused hosted contract passes; production is unchanged.

- Fixed screening's suppression of the existing content-free Private tag notice.
  A completed Private sip can retain its canonical tag notice without entering
  screening or granting sip access. Shared pending content, blocked actors and
  removed tags stay withheld. Focused hermetic and hosted activity checks pass;
  the migration is not production deployed.

- Aligned hosted QA setup with explicit consent, admitted base shared fixtures,
  and inactive scheduler isolation. Later test mutations remain subject to
  screening. Updated legacy media assertions to require private buckets.
  All 56 hosted contracts now have passing evidence across the 55-pass full
  run and the final focused security-assertion correction. The paid QA branch
  was deleted and absence verified. Production behavior is unchanged.

- Replayed all 152 migrations in the second data-less hosted QA branch. The
  refreshed suite reports 32 passes and 24 failures across 56 contracts,
  including a pass for the corrected owner-edit rollback check. Deleted the
  branch and verified its absence after evidence capture; remaining failures
  are still release gates.

- Repaired 84 incorrect production migration statement records after guarded
  forward/rollback rehearsal in disposable QA. One of the initially counted
  85 records was legitimate and remains untouched. Schema and application row
  fingerprints are unchanged; production migration head is unchanged. Recorded
  the exact old/new hash ledger. Fresh automatic replay passed the repaired
  history and reached 113 migrations before scheduler configuration was needed;
  the check branch was deleted. Sprint 1 features remain undeployed.
- Corrected the owner-edit rollback test to inspect canonical tag storage.
  Screened public tag projections cannot establish whether a pending profile's
  stored tag was rolled back; the mutation and cross-owner checks remain under
  the authenticated role.

- Completed approved Apple and PostHog credential provisioning into restricted,
  Git-ignored local files. Apple client-secret signature verification and a
  synthetic PostHog lookup pass; neither credential is deployed. Recorded the
  Apple renewal deadline. Disabled PostHog project session recording and
  verified the saved setting; complete retained-recording evidence remains open.

- Recovered native test results hidden by Xcode diagnostic finalization: both
  attempts ran 446 tests, with six assertion failures in one stale Home
  Workbench expectation. Updated that existing test for the August criterion
  catalog; the focused suite passes 15/15 with a successful xcresult. Corrected
  the prior no-tests-ran interpretation in the sprint tracker.

- Ran the first approved hosted Sprint 1 QA branch and deleted it after
  evidence capture; branch absence is verified. Source replay passed with
  isolated scheduler prerequisites. The full remote suite reported 30 passes
  and 25 failures; production history also contains 85 damaged statement
  records requiring repair. Neither finding is waived.
- Added explicit least-privilege cafe catalog grants for fresh Supabase
  environments. The new grant contract and screening queue contract pass on
  hosted QA. Production remains unchanged; full-suite triage is still open.

- Corrected the compile verification scheme to `MugshotTests` and added a
  generated-manifest check for both test targets. The previous auto-generated
  scheme could pass with no tests configured. Both test bundles now compile;
  earlier app-and-test claims are qualified in the Sprint 1 tracker. The
  isolated unit execution attempt stalled without test results while the Mac
  was locked and was interrupted; runtime acceptance remains open.

- Prepared protected recipient media: legacy own-project profile/visit URLs
  now use one-minute signatures in shared-profile/shared-mugshot responses,
  with no permanent-URL fallback when signing is unavailable. Native profile
  and visit media resolution is implemented and compile-verified; the protected
  bucket migration is implemented and locally RLS-tested, not deployed.
- Added exact author/visit/bucket checks before privileged shared-link media
  signing. Five focused Edge tests pass. Migration `20260913061308` closes
  public user-media buckets and gates reads on current screened references;
  actual hermetic RLS tests pass for anonymous, friend, blocked, Private, and
  owner-recovery paths. Remaining web consumers and isolated remote QA are
  still deployment gates.

- Verified repaired marketing CI and preview deployment. Read-only Storage
  inventory confirmed public profile/legacy photo buckets; protected delivery
  and cache acceptance remain required before screening activation.

- Published the reviewed Sprint 1 implementation and website disclosures to
  their existing draft PRs. Repaired the marketing dependency audit failure;
  local website verification and npm audit pass. Production release remains
  gated on remote QA, configuration and runtime acceptance.

- Preserved owner-level moderation actions after reported content deletion by
  resolving the owner from server-captured report evidence. Deleted content
  cannot receive a hide action, and self-review remains prohibited.

- Aligned raw recipe recipient reads with projection authorization: suspended,
  blocked or unavailable owners/senders no longer retain a raw-table access
  path. Private recipes remain outside provider screening.

- Minimized reviewer queue listings to status/reference metadata; raw content,
  evidence and history now load only through the protected detail path. Owned
  screening review/reconsideration records cascade on account deletion instead
  of retaining free-text reasons after the owner is removed.

- Fenced screening status, queue and preview loads with request identities.
  Old responses cannot replace newer results or strand a background-cleared
  screen; refreshed previews reload their images and restart expiration.

- Bound expressive reaction writes to the initiating account with a V2 RPC.
  Native service and Feed/detail response handling reject account switches;
  legacy Like-only fallback remains available when the RPC is absent. Focused
  PostgreSQL checks reject a mismatched actor and preserve Love behavior.

- Reconciled the Xcode feedback cache against the ledger: 45 packages, with
  one newly recorded build-6 copy suggestion. Preserved the original 44-report
  acceptance history and left the new suggestion Open, outside approved Sprint 1.

- Prepared the Apple provider-encryption key in ignored, mode-0600 local
  configuration without exposing its value. Server provisioning is pending;
  Apple Developer requires sign-in and native access reports a locked Mac.

- Added the new screening queue contract to the actual remote SQL suite.
  It checks sealed worker grants, lease/revision changes, stale approval
  rejection and withdrawal under a disposable fixture guard, then rolls back.
  The same SQL passes hermetic PostgreSQL; remote execution remains pending.

- Prepared retirement of the obsolete `notify-friends-on-new-visit` endpoint.
  Its replacement returns HTTP 410 without reading payloads, looking up devices
  or sending pushes. Read-only production inspection found legacy version 8
  still active; deploying the replacement remains a required release action.

- Removed unrestricted client updates to shared cafe catalog records. Native
  and PWA resolve/insert paths remain available, and trusted server corrections
  remain possible. A PostgreSQL role test verifies the permission boundary;
  no existing cafe rows are rewritten by this migration.

- Closed a shared-text screening gap: displayed drink type/subtype now join the
  existing caption/custom-name allowlist. Edits invalidate prior approval;
  Private notes remain excluded. The forward migration recomputes shared
  payloads without making provider requests.

- Fixed a screening-gate regression for explicitly shared Private recipes.
  Existing recipient access is preserved without sending Private recipe content
  to the provider; friendship alone and anonymous access remain insufficient,
  and dismissal/blocks revoke access. Focused PostgreSQL checks pass.

- Added an inactive-by-default screening scheduler definition with a dedicated
  Vault credential, strict worker URL validation, an idempotent ten-second
  schedule and empty-queue skip. Explicit operational activation remains gated
  by disclosures, no-training verification, isolated QA and server configuration.

- Added database-enforced screening dispatch limits: 60 claims per minute,
  ten per owner, six concurrent leases globally and two per owner. Throttled
  jobs stay pending without consuming attempts. Limits are serialized across
  worker calls, and owner budget records cascade with account deletion.

- Added capability-verified Apple cleanup status to normal and recovered
  deletion responses. Native completion copy distinguishes pending, revoked
  and unconfirmed Apple access from completed Mugshot data deletion. Status
  lookup is service-only and bound to the exact deletion request/job pair.

- Connected native Apple deletion authorization codes to verified server-side
  exchange and an encrypted, account-bound provider cleanup queue. Scheduled
  cleanup waits for confirmed Mugshot identity deletion, retries with leases,
  and erases credentials on success or bounded expiry. Provider failures do
  not block Mugshot data deletion. Synthetic checks cover encryption, staging,
  retry and failure paths; Apple configuration and live acceptance remain open.

- Added the Apple deletion-token exchange/revocation boundary with signed
  identity checks and sanitized errors. Five synthetic tests pass; durable
  storage and deletion-flow integration were pending at that checkpoint and are
  implemented in the later integration entry above. Removed raw error
  objects and job IDs from deletion endpoint logs.

- Made notification events durable while screening is pending, with approval-
  gated delivery, edit/reclaim fencing and 24-hour expiry for held pushes.
  Generated notification copy and lifecycle metadata no longer retain user-
  written names/list titles. Focused synthetic checks pass; production remains
  unchanged. Private-list invitation access is preserved without screening
  Private content; focused tests cover invitation, acceptance, blocks and removal.

- Added matching native, marketing and PWA disclosures for shared-content
  screening, Private exclusions, no model training opt-in, review and appeals.
  Privacy summaries no longer promise the unavailable Passport flow. Disclosure
  publication and processing activation remain coordinated release gates.

- Added report navigation to the current shared-content preview and four
  synthetic reviewer endpoint tests. Authentication, operator revocation,
  privacy withdrawal, bounded requests and media admission fail closed.
  Private/deleted revisions have no preview; live acceptance remains pending.

- Connected legacy and new cafe-list comment reports to durable review,
  enforcement and appeals. Original receipts/evidence survive retries; focused
  synthetic checks pass hide, reversal, ownership and deletion retention.
- Corrected post-save receipts to confirm journal storage without claiming the
  content is already live. Updated native acceptance assertions.

## 2026-09-12

- Added founder queues and native decisions for existing reports and enforcement
  appeals. Expected-account/status checks fence stale decisions; existing audit
  and ownership triggers remain in use. Focused synthetic PostgreSQL checks
  pass enforcement and reversal. List-comment report integration and runtime/
  production acceptance remain pending.

- Connected shared-content queue revisions, bounded worker leases and retries,
  primary/collection publication checks, protected review/status/reconsideration
  RPCs and reviewer media preview. Edits, Storage replacements and privacy
  withdrawal invalidate stale results. Nested recipe fields and public-list
  copies now filter data that must not be exposed. Synthetic queue/projection
  contracts pass. Added native status/reconsideration and operator review screens
  with expiring media and account-bound decisions; generic Debug compile passes.
  Complete surface audit, report enforcement, scheduling and runtime/production
  acceptance remain pending. No production configuration changed.

- Added the standalone moderation provider boundary with Private exclusion,
  metadata stripping, explicit input fields and fail-closed error handling.
  Seven synthetic Deno tests pass. Queue and publication integration progressed in the entry above; no user content has been sent and no worker is deployed.

- Removed the unavailable Journal Passport shortcut and upgrade holding screen,
  along with onboarding and marketing promises. Existing working profile
  summaries remain. The legacy marketing landing now explains unavailability.

- Implemented readable `/profile/username` links with permanent owner aliases
  and deleted-handle tombstones. Existing revoked tokens stay unavailable.
  Anonymous PWA sip/profile recipients and marketing rewrites are implemented
  in companion repositories; public API data is no longer service-worker cached.
  Local handle, Edge type and synthetic browser checks pass; production and
  installed-app acceptance remain pending. Share artwork now stops if the
  anonymous projection cannot load, instead of falling back to owner data.

- Created the dedicated Mugshot OpenAI project; verified all three optional
  training-related data-sharing controls disabled. A synthetic-only moderation
  request returned HTTP 200. No user content was transmitted.
- Implemented versioned Friends-on-profile consent and author consent for
  tagged Friends posts. Legacy clients may withdraw but cannot grant consent.
  The isolated PostgreSQL consent test and iOS Debug compile pass;
  production deployment and runtime acceptance remain pending. See [Sprint 1 delivery](SPRINT_1_TRACKER.md).

## 2026-08-26

- Distributed the completed remediation sprint as TestFlight 0.5.3 (6) from
  exact `main` commit `b498d92`. The candidate passed Simulator and Release
  archive gates; the owner reported completed device QA and explicitly waived
  a redundant connected-iPhone rerun after the final sync. Xcode uploaded the
  archive at 9:37 PM EDT, App Store Connect completed processing, and the build
  is `Testing` for Mugshot Team and Alpha Friends with the published note
  `Welcome to Mugshot!`. Replacement-build product acceptance and feedback
  resolution remain separate.
- Implemented the latest owner-QA Feed and Profile-share follow-up on
  `codex/testflight-feedback-remediation`. The Feed scope rail now rests
  directly beneath the compact subtitle instead of reserving a second
  16-point gutter, and the space from the rail to the first Mugshot card now
  matches the same compact eight-point rhythm above it. The zero-height refresh
  reader moved behind the scope reservation so it no longer contributes hidden
  stack spacing; Your Mix, Friends, and Everyone retain identical control
  geometry, refresh isolation, the 60-point stationary threshold, and the
  continuous slide beneath the header. Profile-share content is explicitly
  sorted newest-first and now retains durable private-Storage photo references
  long enough for the authenticated media service to resolve them before
  rendering. This makes the snapshot grid match the current public Profile
  instead of dropping recent Friends-profile media and falling through to old
  public HTTPS photos. Private Mugshots remain excluded by the profile
  publication contract. The app Debug build/install/launch, 30 focused profile
  and Feed-domain tests after one floating-point assertion correction, the
  corrected single Feed test, the final equal-gap Feed test, live Feed capture,
  live current-profile share render, and same-input comparison boards pass on
  the standard Simulator. A
  read-only production query confirmed that the server projection was already
  newest-first and that the omitted recent rows used durable Storage
  references; no production data or policy was mutated. Full-static passed its
  11 non-Xcode stages, skipped optional `pglast`, and reproduced the known
  Xcode 27 generic XCTest-framework Info.plist packaging failure; the normal
  XcodeBuildMCP app build and focused tests passed. This latest source has not
  been promoted to a connected iPhone or TestFlight.
- Implemented public Profile sharing on
  `codex/testflight-feedback-remediation`. The owner Profile menu now opens a
  dedicated Mugshot share hub instead of handing iOS a bare URL. It renders
  exact 1080×1920 Story and 1080×1350 Post snapshots from the recipient-visible
  profile projection, preserving the 112-point banner, foam-white statistics
  dock, public identity details, compact Favorite Spots, four-tab rail, and
  portrait Mugshot grid. The activity payload includes the selected artwork,
  concise `Add me on Mugshot — @handle` copy, and the canonical active profile
  URL with a branded link preview. Private Mugshots and private journal data
  never enter the share content model. Eight focused Editorial Atlas tests, a
  normal Simulator build/install/launch, full Story export inspection, and the
  owner native-share handoff pass. The export was corrected during acceptance
  so oversized profile content anchors at the hero instead of cropping away
  the banner and statistics dock. The exact source then built with the named
  development profile, installed, and launched successfully as
  `co.mugshot.app.dev` on Joe's connected iPhone. This is physical
  build/install/launch evidence only; hands-on Profile share acceptance remains
  with the owner and TestFlight remains untouched.
- Implemented the next Simulator-QA polish batch on
  `codex/testflight-feedback-remediation`. Profile exploration maps keep the
  existing Mugshot MapKit surface, pins, clustering, cafe count, and location
  control but no longer render the redundant owner-named ratings legend below
  the map. Feed gives every scope subtitle the same compact layout footprint,
  so choosing Your Mix no longer shifts the scope control; its two-line
  matching sentence uses the existing space with tighter line spacing.
  Structured comment mentions now route by the mentioned account record rather
  than reusing the post-tag lookup, so a mentioned-only person opens the
  existing profile and friendship flow. The fast no-Simulator gate, app Debug
  compile, and all 16 focused Sip Detail presentation tests pass. A normal
  Simulator build/install/launch then verified that Your Mix and Friends keep
  the scope control at the same vertical position with the full subtitle
  visible, Amanda's live profile map has no ratings box beneath it, and the
  live structured Amanda mention retains its mint/bold treatment. End-to-end
  mention-tap feel remains in the owner's active QA rather than being promoted
  as physical or TestFlight acceptance.
- Implemented the second Editorial Atlas physical-QA follow-up on
  `codex/testflight-feedback-remediation`. Friend profiles no longer render or
  request the low-value Taste overlap card, and sparse identity metadata,
  favorite drink, Instagram, and website details now share a compact wrapping
  rail instead of leaving a tall single-column gap. The Favorite Spot reason
  picker replaces its undiscoverable horizontal category scroller with a fully
  visible two-column grid for Drink, Vibe, Food, Occasion, Service, and Make it
  yours; accessibility sizes use one column, and Make it yours exposes the
  existing validated 30-character custom descriptor field immediately. The
  profile shell is now eager around its still-lazy media grids, and cafe card
  title geometry is stable, removing the nested-lazy content-height feedback
  loop that made the Cafes tab jitter instead of scrolling. Five focused
  profile tests, the normal Debug build/launch, the live Amanda profile, custom
  descriptor entry, and repeated scrolling through all 11 visible cafe cards
  passed on the standard iOS 27 Simulator. The full-static non-Xcode stages
  passed; its generic no-Simulator test packaging remains blocked by the known
  Xcode 27 XCTest-framework Info.plist harness issue, while the equivalent
  XcodeBuildMCP app build and focused tests pass. This repaired source has not
  yet been promoted back to a connected iPhone or TestFlight.
- Implemented the first Editorial Atlas physical-QA follow-up on
  `codex/testflight-feedback-remediation`. The shared profile returns to the
  112-point banner token while retaining its foam-white statistics dock,
  replaces image-heavy Favorite Spots with a compact descriptor/cafe text
  rail, and changes Add Favorite Spot to choose a Drink, Vibe, Food, Occasion,
  Service, or custom reason before choosing the cafe. Profile visibility is
  now explicit and owner-controlled: Friends Mugshots remain in Friends Feed
  but also appear on the public profile by default; an account setting can
  reduce the profile back to Everyone-only, and Private Mugshots remain absent
  from authored, cafe, map, and tagged profile projections in every state.
  Composer and Publish copy disclose that distinction. The sealed
  caller-bound Favorite Spots and profile-visibility contracts pass the focused
  PGlite ownership/privacy suite, including default/on/off behavior, anonymous
  profile links, canonical cafe stitching, tagged hides, and direct-table
  denial. The app build/launch, five focused Swift tests, rendered owner profile,
  and reason-first Add Favorite Spot journey pass on the standard iOS 27
  Simulator. Migration `20260826143102_profile_editorial_atlas.sql` is live in
  the connected Mugshot Supabase project; all expected tables/RPCs resolve, no
  advisor error was introduced, and existing cafe/sip/media rows were not
  rewritten. Physical acceptance of this follow-up and TestFlight acceptance
  remain separate owner-promoted gates.

## 2026-08-25

- Implemented the approved Editorial Atlas shared profile redesign on
  `codex/testflight-feedback-remediation`. Owner and friend profiles now share a
  photographic hero, foam-white tappable Friends/Sips/Cafes dock, streamlined
  identity and actions, up to three visual Favorite Spots, and four public tabs
  in the approved Mugshots, cafes, map, and tagged order. The map tab embeds the
  existing Mugshot MapKit surface, numeric pins, clustering, rating legend, and
  location control without dotted routes or a replacement map style. Mugshot
  and tagged grids retain 3:4 portrait crops; cafes use two-column visual cards.
  Owners can choose Favorite Spots from Mugshot/history or Apple Maps, assign a
  categorized or custom descriptor, reorder them, hide a tagged Mugshot from
  the profile, or remove their tag. The additive Supabase contract seals direct
  table access, exposes caller-bound mutations, groups cafes by canonical
  identity, restricts all public tabs/stats to Everyone content, keeps old v3
  profile/highlight clients compatible, and adds the new owner data to export.
  Profile Highlight is absent from the new UI. The profile-specific hermetic
  database contract, four focused Swift tests, full-static 12/0/1, all four
  deterministic Simulator tabs, and the final same-viewport visual comparison
  pass. The deterministic owner fixture also verifies profile actions, the
  Favorite Spots editor, tagged-grid controls, and the Hide from profile /
  Remove my tag sheet. A signed `iphoneos` Debug package builds and verifies locally.
  Per owner direction, physical-device testing is intentionally deferred until
  explicit promotion and is not a completion gate for this Simulator-scoped
  sprint. No migration was deployed.
- Implemented the second consolidated Simulator-QA follow-up on
  `codex/testflight-feedback-remediation`. The Feed scope pills now stay fixed
  during pull-to-refresh and the first 60 points of upward scrolling, then move
  continuously beneath the clipped Feed header over their measured height;
  this removes the abrupt lazy-stack disappearance while preserving Feed
  reselect-to-top. Log a Sip now offers 12–18 preparation-specific criteria
  across every parsed drink preparation and Home brew method, keeps the
  suggestion rail stationary above selected criteria, and preserves the
  existing score/importance contract. Central Add always creates a fresh blank
  draft, every composer step has a native X plus Back when applicable, and an
  explicit Resume draft action opens the only saved draft directly or presents
  a picker when several exist; Journal draft routes remain unchanged. Cafe
  detail now recognizes durable `mugshot-storage://` poster references as
  remote Storage media instead of sending them to the local cache. A read-only
  production aggregate confirmed Sightsee has two complete visits with poster
  references and ten photo rows; no records, Storage objects, or policies were
  mutated. Cafe identity now read-stitches same-name/same-address provider
  records across reversed address formats, optional ZIP codes, and guarded
  same-location fallbacks. Map pins, personal library projection, Cafe Details,
  and Map preview combine visits and poster media across every stitched remote
  cafe ID without rewriting production rows. A read-only production check
  confirmed the three Tiny Nook records at 267 Rutledge contain three complete
  sips and five photo rows together. All 28 earlier focused criteria,
  Feed-motion, draft-domain, and cafe-media tests passed; four additional Feed
  timing and cafe-stitch tests plus a normal Simulator build/install/launch
  passed. The preceding source also built with development signing, installed,
  and launched as `co.mugshot.app.dev` on Joe's connected iPhone. The latest
  Feed-motion source passed its focused test and fast static gate, then built
  installed, and launched on that iPhone after it was unlocked. This is
  physical app-launch evidence only; manual motion acceptance remains.
- Implemented the consolidated Simulator-QA follow-up on
  `codex/testflight-feedback-remediation`. Reselecting Feed now scrolls to the
  top; the Your Mix/Friends/Everyone control participates in feed scrolling so
  the fixed Feed header and actions remain compact after it leaves view.
  Journal hides its redundant toolbar profile action behind a disabled feature
  flag and routes Taste Passport to a Mugsy upgrade holding screen. Composer
  navigation now uses the single native toolbar control surface, drink-context
  suggestions exclude unrelated espresso or matcha criteria, and criterion
  importance persists by account and criterion scope without carrying visit
  scores forward. Publish preserves its accepted preview, caption position,
  and share flows while restoring the compact inline Audience, Raw note, and
  Tag people controls; private-note editing remains in the reflection flow.
  Cafe detail now renders every viewer-visible remote Mugshot returned by the
  existing RLS-scoped query before falling back to local history, and missing
  local media says `Photo unavailable` instead of `Legacy sip`. Seventeen
  focused composer/domain tests, the Feed reselect and Taste Passport UI
  journeys, full-static 12/0/1, and a normal Simulator build/install/launch
  passed. Manual Publish, criterion, close-control, and cafe-detail retesting
  remains part of the active Simulator walkthrough.

## 2026-08-24

- Implemented the revised 44-report TestFlight remediation candidate on
  `codex/testflight-feedback-remediation`: identifier-based tabs preserve the
  Map, Feed, Add, Saved, Journal order while signed-in launch defaults to Feed;
  Journal and Feed are more compact; Publish supports direct summary edits and
  recoverable photo deletion; comments retain one-level reply structure; and
  post likes now support Like, Love, Laugh, and Yummy through an additive,
  caller-bound Supabase contract. Share-card output now includes a safe
  city/state and `@handle` with corrected export bounds, while the approved
  share hub/sheet and Publish-preview geometry remain unchanged. Added a
  review-only code-native Mugsy vector PDF exporter, cafe address-order
  reconciliation, focused Swift tests, a hermetic post-reaction contract, and
  the privacy-safe 44-report ledger. Caption entry now occurs only on Publish,
  and closing a successful Add flow returns to the last non-Add tab with Feed
  fallback while an explicit Passport action still routes to Journal. Local
  acceptance passed 425 unit tests, eight focused UI journeys, visual review of
  all 43 screenshots plus the text-only report, and full-static 12/0/1. A
  signed Debug build and install passed on Joe's iPhone; runtime launch was
  denied because the phone was locked. Physical runtime, production reaction
  configuration, replacement TestFlight acceptance, and report resolution
  remain separate pending gates.
- Implemented TestFlight-feedback polish for Feed and Map on
  `codex/feed-map-launch-polish`. Feed now keeps the Your Mix subtitle to two
  lines and reduces the scope-control-to-first-post gap from 18 to 8 points.
  Map camera reconciliation now preserves a current-location request that
  arrives while its broad launch fallback is still settling, so authorized
  launches center without requiring the location button. Added focused camera
  arbitration coverage. Full-static passed 12/0/1; the focused tests compiled
  in the Simulator-hosted app test bundle and remain queued with signed-device
  launch acceptance for the next consolidated runtime pass. Updated Current
  product status and Current sprint. Published as PR #57.
- Accepted the first real signed-device sandbox background delivery from a
  normal second-account like: the minute worker completed one send on its first
  attempt, Activity showed the unread item, the authoritative unread count
  reached zero after opening it, and its in-app destination routed correctly.
  The Feed bell stayed at `1` until activation, so
  `codex/activity-unread-badge-sync` now makes Feed observe the shared Activity
  store directly. Full-static passed 12/0/1, the signed build/install/launch
  passed, and a second first-attempt sandbox send physically proved the
  authoritative count, Activity marker, and Feed bell all clear immediately
  without relaunch. Updated Current product status, Current sprint, Feature
  status matrix, Notification system, Product roadmap, and TestFlight handoff.
- Physically launched the signed sandbox Debug app and accepted notification
  permission through its just-in-time Activity education. The settings surface
  reported the iPhone registered, and a privacy-safe aggregate backend check
  confirmed one active sandbox installation with badge sync. Saving master
  push off removed the sealed registration; restoring it recreated the row
  with every category true. A terminated cold launch restored the account and
  refreshed registration. No token, account ID, content, deep link, or synthetic
  production Activity was used; real cross-account APNs delivery remains.
  Updated Current product status, Current sprint, Feature status matrix,
  Notification system, Product roadmap, and TestFlight handoff.
- Installed the active `Mugshot Debug Push Development` profile and added
  device-only manual Debug signing so physical builds select it without
  changing Simulator or extension signing. The connected-iPhone build passed
  with the expected development identity, named profile,
  `co.mugshot.app.dev`, `MUGSHOT_PUSH_SANDBOX`, and
  `aps-environment=development`; the app installed successfully. The first
  remote launch was denied because the phone was locked, so runtime notification
  acceptance remains pending. Updated Current product status, Current sprint,
  Feature status matrix, Notification system, Repository map, Product roadmap,
  and TestFlight handoff.
- Generated `Mugshot Debug Push Development` for `co.mugshot.app.dev` with the
  existing development certificate and registered iPhone. Apple reports the
  profile active through 2027-08-24 with App Groups, In-App Purchase, and Push
  Notifications. Browser file handoff did not persist the download, and
  Xcode's command-line automatic retrieval failed because no Apple account is
  configured locally; download, installation, and physical acceptance remain
  pending. Updated Current product status, Current sprint, Feature status
  matrix, Notification system, Product roadmap, and TestFlight handoff.
- Implemented the source-build-5 iOS notification lifecycle: typed sandbox and
  production APNs environments, development/production entitlements,
  capability-gated v3 badge registration, shared authorization with nearby
  reminders, account-bound foreground/tap refresh, authoritative icon badges,
  injectable system/backend interfaces, truthful availability copy, and
  privacy-safe lifecycle analytics. Added focused coordinator, badge, signal,
  environment, and analytics tests. Full-static passed 12/0/1 with only the
  optional `pglast` parser skipped; 34 focused Simulator-hosted tests and a
  Simulator build/install/launch with Activity-surface inspection passed. A
  connected-iPhone build verified the Debug bundle/entitlement/environment
  selection and then failed closed because the installed development profile
  lacked `aps-environment`. Push Notifications was then enabled for the Debug
  App ID without creating redundant SSL certificates; generation and
  installation of the replacement development profile remain pending, so
  physical delivery is not accepted.
  Updated Notification system, Current sprint, Current product status, Feature
  status matrix, Real data flow status, Repository map, Product roadmap,
  PostHog analytics plan, and TestFlight handoff. Published and merged the
  implementation as PR #50 (`0d1cf21`).
- Added backward-compatible v3 APNs device registration and final delivery
  revalidation, including opt-in authoritative unread badges while retaining
  both v2 RPCs and the existing route envelope. Updated Notification system,
  Current sprint, Current product status, Feature status matrix, Real data flow
  status, Repository map, Product roadmap, and Supabase release workflow.
- Added the fail-closed canonical one-minute Activity delivery schedule using
  Vault, `pg_cron`, and `pg_net`; source and disposable QA are verified and the
  live deployment workflow remains in progress.
- Codified `deliver-activity` as a service-key-authenticated Edge Function with
  platform JWT verification disabled in `supabase/config.toml`; the worker
  still performs its own constant-time `apikey` check and supports a dedicated
  cron credential separate from its internal admin key.
- Disposable QA exposed and closed an inherited anonymous `visits` write
  grant. The share-link contract now enforces the current viewer rule: Everyone
  links are anonymous-readable, while Friends links require an eligible
  signed-in viewer.
- Replayed all 125 migrations through head `20260824165630` on a data-less
  Supabase branch, passed all 54 remote SQL contracts, and proved the single
  minute worker reaches its authenticated fail-closed state without APNs
  secrets. Updated Notification system, Current sprint, Current product status,
  Feature status matrix, Real data flow status, Product roadmap, and Supabase
  release workflow.
- Added a one-time production schedule cutover guard after live inventory found
  69 stale pending delivery attempts and no Activity cron job. Attempts older
  than 15 minutes become cancelled without deleting or suppressing in-app
  Activity; fresh and processing work is preserved. Full-static passed 13/0/0
  across 184 SQL files, and the disposable branch reached migration 126 with
  all 54 remote contracts green.
- Released migrations `20260824162710` through `20260824171405` and worker
  version 6 to production. Local/live history aligned at 126 migrations; the
  v3 capability and grants are live; protected users, visits, Activity events,
  preferences, Home data, and Storage fingerprints were unchanged. Exactly one
  Vault-backed minute job returned protocol-v3 HTTP 200 with zero claims after
  the 69 stale attempts were expired. The disposable QA branch was deleted.
- Verified the notification backend branch with the backend gate (12 passed,
  zero failed) and full-static gate (13 passed, zero failed), including local
  parsing of all 183 SQL files.
- Implemented and locally verified the Home Workbench, recipe memory, structured
  brew projection, and associated social/product checkpoint upgrades on
  `codex/home-workbench-sprint`.
- Established the living documentation index, current notification runbook,
  active sprint ledger, documentation policy, and freshness verification.
- Reconciled current product, architecture, data-flow, roadmap, analytics,
  Supabase, verification, and TestFlight documents with source build 0.5.3 (5).
- Published and merged the documentation/Home Workbench baseline as PR #46;
  synchronized local and remote `main` at merge `f91e2a4`.

## 2026-08-09

- Configured the production APNs key, sandbox and production topics, and durable
  Activity delivery schedule. Apple accepted both provider/topic probes; real
  device delivery and tapped cold launch remained pending.

## Earlier history

Use dated audits, checkpoints, deployment gates, and Git history for earlier
evidence. Those records remain historical rather than being rewritten here.

### Native protected-media preparation — September 13, 2026

Implemented in source: own-project legacy profile/visit public URLs now resolve
through viewer-authorized Storage signing for 60 seconds. Avatar, banner, and
visit-photo views discard displayed bytes on account/foreground changes and
reauthorize visible images every 55 seconds. Signed image downloads bypass the
shared image memory/disk caches; profile-share artwork uses an ephemeral session.
Foreign image compatibility remains under audit. Previously downloaded or cached
public copies cannot be recalled by this change.

This changes product media loading, Storage compatibility, and privacy behavior.
Production buckets are still public where inventoried; protected-bucket policies,
remaining media consumers, consolidated runtime acceptance, and deployment remain
open. Focused parser tests are added for own-origin, traversal, query, and bucket
boundaries. Compile/static evidence will be recorded after this source batch.

### Protected web-media compatibility — September 13, 2026

Public cafe-list HTML now resolves user photos with the anonymous publishable
client and Storage RLS, with no privileged signing or permanent URL fallback.
Successful pages use private/no-store headers instead of shared caches. Six
focused Deno media tests pass, including anonymous Storage denials; the cafe-list
entrypoint type-checks.

The companion PWA now routes every user-image element through protected loading;
only bundled branding retains raw image elements. It clears signed blobs on
account/visibility/source changes, refreshes Storage authorization, and refreshes
shared-link projections every 45 seconds while visible. Postcard export waits
for image authorization/decoding and fences account changes. Seven focused web
tests, TypeScript, Vite build and targeted new-file ESLint pass. Existing upload
regression checks exposed stale header expectations; committed "Log a Sip" copy
was preserved and test expectations corrected.

This affects media loading, web sharing, Storage compatibility and privacy.
Production buckets and Edge Functions remain unchanged. Live signing/CORS,
remaining native direct-image consumers, cafe admission, telemetry/data export,
full isolated QA and consolidated runtime/deployment acceptance remain open.

### Native media consumer closure — September 13, 2026

Source inspection found one remaining native `AsyncImage` consumer: companion
avatars in the Log a Sip form. It now uses the existing protected-image component
while preserving its initials fallback, size and appearance. The anonymous
Mugshot projection request now uses an ephemeral session without a URL cache and
checks cancellation before decoding. This changes media-loading/privacy behavior;
no Storage schema or production configuration is changed by this follow-up.

The native source inventory has no remaining direct `AsyncImage` calls or shared
URLSession data calls. Other `Data(contentsOf:)` calls found by the inventory read
local draft/library/photo-cache files, not remote Storage URLs. Focused generic
Debug compilation is the verification gate for this contained consumer change;
consolidated runtime and live Storage acceptance remain pending.

### Analytics erasure adapter — September 13, 2026

Historical adapter-only checkpoint; superseded by the queue integration below
and the current [analytics plan](POSTHOG_ANALYTICS_PLAN.md).

Audited native event snapshot construction: content-presence booleans and
controlled values are used instead of raw captions/notes. The PostHog identity
maps to the Supabase UUID, but the local deletion worker has no PostHog cleanup
integration. Read-only project metadata confirmed project `521217` matches the
native public token. No person/event records were read or deleted.

Added `delete-account/analytics.ts` for exact-account person lookup, scoped
cleanup submission, and asynchronous verification with submission-time fencing.
Four synthetic Deno tests pass, including stale receipts, partial cleanup,
owner mismatch and oversized response rejection. The adapter is not connected
to production or the deletion worker. Durable queue integration, scoped personal
API-key setup, SDK queue/reset handling and disposable-account acceptance remain
required. This is a privacy/analytics and backend-provider contract change; it is
not evidence of completed analytics erasure.

See [PostHog analytics plan](POSTHOG_ANALYTICS_PLAN.md) for the current contract
and authoritative provider references.

### September 13 analytics erasure queue integration

Added a durable account-bound PostHog erasure queue before identity deletion,
service-only lease/retry RPCs, scheduled worker integration, and a separate
native analytics cleanup receipt. The focused PGlite contract passes identity
ordering, surviving job removal, stale leases, other-account alias isolation,
and identifier clearing on verified completion. Provider acceptance remains
pending; event verification does not certify recordings. Production remains
unconfigured. See [analytics plan](POSTHOG_ANALYTICS_PLAN.md) for outstanding
SDK, support, credential, recording, and disposable-account gates.

Analytics queue checkpoint verification: seven synthetic Deno adapter/worker
tests passed; the backend gate passed 11 checks with no failures (optional
`pglast` parser unavailable; actual PGlite contracts passed). Generic Debug
Simulator build-for-testing compiled successfully. Documentation validation and
diff whitespace checks passed. No Simulator runtime or remote mutation ran.

### September 13 analytics accepted-submission retry fix

Persist provider acceptance separately from completion so pending erasure polls
its existing receipt instead of repeatedly enqueueing deletions. The focused
worker regression and actual queue contract verify this state survives retries.
SDK source inspection also confirmed reset/close do not dispose current disk
queues and app startup precedes deletion recovery; this remains an explicit
implementation gate in the [analytics plan](POSTHOG_ANALYTICS_PLAN.md).

Verification: eight synthetic Deno tests, the focused PGlite queue contract,
and documentation/whitespace checks passed. No native source changed, so no
additional compile or Simulator run was needed for this follow-up.

### September 13 native analytics deletion boundary

Moved SDK startup after account recovery. The real deletion POST now requires a
durable local analytics marker and closes telemetry for the rest of that process.
The next eligible launch purges only the configured PostHog namespace before
setup; failure keeps analytics off. Journal/media/Auth files are preserved.
Added isolated Swift disposal checks and a facade suppression/restart test.
The backend waits five minutes after identity removal; SDK requests use bounded
ephemeral sessions. Runtime and older-client/multi-device ingestion acceptance
remain open; see [analytics plan](POSTHOG_ANALYTICS_PLAN.md) for exact limits.

Verification: generic Debug Simulator build-for-testing compiled; fast gate
7 passed / 0 failed; standalone Swift quarantine and focused PGlite hold/queue
contracts passed. The native facade test compiled but awaits the consolidated
Simulator test run. No remote mutation or live provider upload was performed.

### September 13 shared cafe text screening

Native/PWA clients can supply cafe catalog text; provider IDs alone are not
verified provenance. The displayed cafe name/address/city/country/website now
joins the screening payload for shared visits, profile favorites, list items
and direct cafe recommendations. Empty notes no longer auto-approve unchecked
catalog text. Private-only visits/lists return before catalog lookup and still
produce no payload. Coordinates and provider place IDs are omitted.

Server catalog text corrections invalidate dependent revisions/leases in the
same transaction. Rebuilding snapshots is idempotent and does not append text
repeatedly. The migration rebuilds affected snapshots locally without provider
calls; it leaves direct catalog rows unchanged. Tests verify a pending public
list item is withheld, a correction invalidates approval, names/addresses enter
snapshots, and Private notes/selections stay excluded.

Direct catalog insert provenance and raw catalog read/projection admission
remain open. This is a shared-content screening fix, not a claim that all cafe
catalog surfaces are moderated or production configured.

Verification: backend gate 11 passed / 0 failed / 1 optional parser skipped;
focused actual-PostgreSQL tests passed after the final payload minimization,
including direct cafe recommendation invalidation. Documentation and whitespace
checks passed. No native source changed. No Simulator session or production
mutation ran.

### September 13 PWA sip-detail compatibility and account scoping

The raw-note concern resolves to an existing backend contract: legacy notes are
routed to the owner-only table and constrained null. Direct SELECT on both notes
and protected brew columns is revoked. PWA detail still requested them, so its
whole visit query could fail. The companion source now selects safe columns,
uses owner/shared recipe RPCs for brew method and drops the unused notes field.
Account/generation-scoped query keys, cancellation, cache removal and final
session checks prevent a late owner response from being reused after switching.

Three focused hook tests pass, along with TypeScript, focused ESLint and Vite
build checks. These are local synthetic checks; runtime/production acceptance
remain pending. The outward field inventory also identified shared `city_state`
and rating labels for screening-policy verification; do not infer full audit
completion from this compatibility fix.

PWA checkpoint `5f58528` is committed on `codex/sprint-1-sharing` for draft
PR 13. Native/backend source is unchanged in this follow-up.

### September 13 displayed visit location and rating labels

Verified native/PWA rendering uses `city_state` and custom names from `ratings`
and `category_scores`; these fields were missing from the visit screening text.
The new migration adds those displayed labels with a strict projection. Numeric
scores/weights, internal IDs, private notes and unexpected nested properties
are not serialized. Changing a displayed location/label invalidates approval;
changing only a numeric score or hidden metadata does not enqueue new text.
Private visits still return a null payload before any added text projection.

The focused PGlite screening/projection suite passes, including custom labels,
nested-field exclusion, revision changes and Private withdrawal. This is a
Supabase/privacy contract change with no native or web source changes. Remote
full-history QA and production activation remain pending; direct cafe catalog
admission is still open.

Checkpoint verification: focused PGlite behavior contracts passed and the fast
gate passed 7 checks with no failures. Documentation and diff checks passed.
No app build, Simulator session, provider request or production mutation ran
for this SQL-only change.

### Repair follow-up verification

Added an isolated Auth session-identity regression and corrected duplicate Xcode
log counting. The signed app reaches Feed using a local synthetic Auth backend.
Live MapKit reproduced suggestion-selection cancellation during keyboard/viewport
changes; the follow-up protects the selected lookup from viewport refreshes.

The repaired Burlington suggestion opened its cafe card and Log a Sip in live
MapKit acceptance. Pins survived reflection navigation and relaunch/resume;
keyboard Done left the draft unpublished. The final Debug candidate compiles and
launches. These runtime checks used synthetic local app data; live hosted, physical
device and production rollout gates remain pending.

Recorded the remaining repair acceptance gates and the complete shared-media
function deployment set. This documentation checkpoint makes no additional
runtime or production acceptance claim.

Follow-up hosted runtime acceptance passed email sign-in, profile setup, session
restoration, all four reaction saves, and visible rollback on a forced save
failure. The disposable hosted branch was deleted and its removal verified.
Remaining interactive acceptance, signing and production rollout remain pending.

Apple Developer now has Associated Domains enabled for the dev app and a
regenerated development profile for the existing iPhone/certificate. Local profile
retrieval and signed installation remain pending: Chrome blocks the download by
organization policy, and Xcode authentication is required for managed retrieval.


Xcode authentication and managed profile retrieval subsequently succeeded. The
production-connected repair dev candidate (0.5.3 build 6) compiled and installed
on the iPhone; launch remains blocked by the phone lock. One focused hosted
publishing UI test passed the single notice with historical inclusion off.
Harmless content screened automatically, authored Hide/Show worked, a genuine
synthetic provider flag was recorded, and a synthetic report reached its queue
with one operator alert. The final hosted QA branch was deleted and only main
remains. See the repair status for the precise remaining acceptance gates;
production repair deployment remains held.

After the owner unlocked the iPhone, the installed repair dev app launched
successfully and its running process was confirmed. This resolves the physical
launch blocker; owner screen acceptance, installed links and production repair
rollout remain pending.

The owner confirmed that the repair dev build loads the real account and older
photos correctly. Remaining feature acceptance and the backend repair remain
held; this confirmation is limited to account and photo compatibility.

The owner also confirmed that the readable Joe profile URL delivered to the
installed dev app opens the correct profile. Cross-app universal-link selection
and preview acceptance remain distinct pending checks.

Owner physical acceptance now includes automatic app opening from the external
readable profile link, Muddy Waters selection from Charleston, draft pin
persistence and audience-labelled Publish. Production repair is still pending;
a fresh read found 70 technical failures (54 provider_configuration, 15
invalid_input, one screening_unavailable), with human approval preserved.


## 2026-09-14 — Repair production cutover

Applied the three repair migrations with all 72 original-table fingerprints and
bucket visibility unchanged. Deployed all five matching functions and re-enabled
screening. Audited and requeued 70 technical-failure revisions while preserving
the human approval. Recovery completed with 69 automatic approvals, zero pending/flagged items and
one explained missing-media service item.

Fresh backups restored 338 objects (445,112,136 bytes) byte-for-byte and 6,230 rows
across 76 typed tables. The final hosted checks passed real four-photo automatic
approval, bounded malformed-media retries, Private withdrawal, separate service
and flagged queues, and approval/rejection reason rules. All QA branches were
deleted. The repaired production-connected dev build is on the owner's phone;
no TestFlight distribution or App Store submission occurred.


Recovery finished with 69 automatic approvals and no content flags. One August 29
Matcha references two files absent from all retained backups and the phone cache;
it is a service issue, retains historical visibility and was not falsely approved.
A focused worker follow-up records sanitized missing-object HTTP/code diagnostics;
its seven tests passed and the updated function is deployed. Final production
counts remain 82 posts, 18 users and 338 objects. See the repair status for the
specific recovery action. No TestFlight build was distributed.


## 2026-09-14 — Correction to public-profile preservation claim

Directly verified that Amanda's 15 Friends posts are excluded by the separate
historical-publication opt-in rule, including 14 with successful screening. Her
11 Everyone posts appear. The prior screening-transition check did not prove
public-profile inclusion; the earlier visibility claim was too broad. This
read-only diagnosis makes no publication or moderation-policy changes. Current
evidence and the requested policy clarification are in REPAIR_SHARING_STATUS.md.


## 2026-09-14 — Restore historical Friends profile visibility

At the owner's explicit request, restored the existing complete Friends-post set
on authored/tagged public profiles, retaining explicit opt-outs, per-profile hides,
blocks, enforcement and Private exclusion. The additive migration preserved all
72 original-table fingerprints and changed no post audiences or consent records.
Amanda's August 29 Matcha now appears in the actual anonymous profile response.
A focused restoration regression and signed Debug compile passed. Removed the
now-obsolete historical opt-in checkbox from the single new-post notice. The
missing-photo service issue remains separate and no content was falsely approved.
