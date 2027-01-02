---
document_type: living
status: current
last_verified: 2027-01-01
---

## Saved recipes and Home development preview — 2027-01-01

The approved E experience uses **Saved → Recipes**, above Cafes and Lists, and **Add → Home**. Someone with a finished drink can go directly to photos and a name. The same three-step composer handles a usual, an adjusted recipe or a drink from scratch. Make Again is independent of the sip score. Journal and recipe history retain actual preparations. A homemade ingredient ends with a private batch receipt.

In development build 85, a drink with a linked homemade ingredient offers optional [quick ingredients](HOME_RECIPES_IMPLEMENTATION.md#saved-recipes-and-home-in-add). **Oat latte** adds milk and espresso in one tap. Individual milk, espresso, matcha and hojicha choices create ordinary editable rows. Manual entry remains available.

Development build 84 addresses a stack overflow when opening Home from Log a Sip on iPhone. Each Home step renders separately in the same composer. Existing recipes, drafts and saved covers need no migration for this fix.

Starting in development build 83, an eligible recipe or cafe can keep one small cover from the original post on this iPhone at no added provider fee. It stays available offline while the item and its import receipt remain saved, until replaced or hidden. Automatic covers are excluded from sync, backups, posts and collages. Access, source quality and a subject match are required. A missing cover never blocks saving. Existing poster images, personal photos and original attribution remain separate. See [Home](HOME_RECIPES_IMPLEMENTATION.md#saved-recipes-and-home-in-add) and [social covers](SOCIAL_IMPORT_PILOT.md#private-recipe-and-cafe-covers).

This development preview supersedes the December library and setup-first Home descriptions below. Release settings, production contracts and TestFlight are unchanged. Hardware acceptance and live sharing remain separate checks.

## Cafe matching development preview — 2027-01-01

In development candidate 81, tap **All** on Map to search the visible
area for cafes and coffee shops, including places with no Mugshot visits.
The map combines Apple results with existing pins. New unrated places
use mint pins. Pan to another area or tap **All** again to refresh.
Zoom in if the region is too large. Apple can return a subset of nearby
businesses. The map opened from Saved keeps its own results.

Tap **More details** to open the large sheet. Cafe Details can find an
independent listing beyond the
original 87 search inputs. The [Debug index](LOCAL_CONFIG_SETUP.md)
contains 245,790 US businesses, including cafes, bakeries and tea shops.
This is a count of possible inputs. Coverage depends on local address
and name agreement, source freshness and whether Google returns a single
candidate. Area searches and compact previews skip the Google lookup.

Google can return a single result for the wrong branch. Check the
Google listing name and use **Wrong location?** to hide a listing.
Choose a replacement or tap **Undo** in the picker. Without a match,
**Find on Google** opens the picker.
Flagging a pilot result keeps that ID hidden for this viewer on the device.
A local correction does not change the shared catalog, past visits or
other viewers' listings. The Apple map, save and sip actions remain
available without Google. See [matching and privacy](REAL_DATA_FLOW_STATUS.md).

During build 81 Simulator checks, **All** found five pins in a Folly Beach
map view. Switching to **Visited** cleared them. Returning to **All** brought
them back. All five loaded live cards during testing, including Center
Street Coffee and Dead Low. Neither appeared in the original 87 inputs.
Dead Low showed all seven days of hours in **Overview** and a separate
**Reviews** tab. This sample does not establish coverage elsewhere.

Device acceptance for build 81 and production configuration remain open.
The review migration remains local. There is no TestFlight handoff.

### Earlier build 80

The signed development package contained 87 public search inputs, including
six Cafe field trip stops with no preset Google IDs. It also had a separate
snapshot of 44 reviewed links. These counts can overlap. During Simulator
checks all six stops returned one candidate each and loaded the requested
Google ID. This does not establish accuracy for the full catalog. The
Simulator also showed a different branch after a manual choice, kept
a flagged listing hidden across a relaunch and restored one after Undo.

Build 80 from `685fc2d` replaced development 78 on the iPhone 16 Pro.
The app and shared group retained all 59 files checked against the backup.
Coava Coffee Roasters in Portland returned one live candidate. The SDK
loaded the requested ID and the app stayed running after the console
disconnected. TestFlight remained on build 9.

### Earlier build 79

Build 79 looked up reviewed matches by catalog or Apple ID. Search
choices lasted for the current screen. The review migration passed
focused local database tests. With shared review unavailable, the
signed Debug build used a short-lived snapshot of 52 reviewed Apple
and Google pairs from 121 rows plus four new storefronts. The count
reflects public website review and MapKit checks. Google has not
independently validated the full batch. Source links and catalog data
remain outside Git. The signed build passed local package checks.
Installation and live review of its new matches were still open.

## Cafe Details development preview — 2027-01-01

Cafe Details uses the common screen in Saved, Map, Feed and Journal.
The native cafe header, Apple Maps and bottom actions work without Google.
A matched Places UI Kit Essentials card can show photos, price and
opening status. **Overview** includes the address and weekly hours where
available. **Reviews** opens within that same card. When the card is
unavailable, the cafe, native photos and journal stay accessible.
Eligible locations also have an external hours and reviews link.

The Mugshot cafe score averages shared ratings visible to the current
viewer. Separate sections show personal sips, friends and public posts.
See [data ownership](REAL_DATA_FLOW_STATUS.md) and [local setup](LOCAL_CONFIG_SETUP.md).

### Earlier build 78

Development build 78 used a restricted Places UI Kit key in the Mugshot
Google Cloud project. In the app on an iOS 26.3 Simulator, the known Google
place ID for Storyville Coffee showed its photo collage, current hours
status and inline reviews. A coordinate query at the same address returned
a different ID without the fields needed to verify it. Apple-only listings
in build 78 kept the external link and skipped the automatic query.

On the development iPhone 16 Pro, build 78 replaced 76. All 58 backed-up
app and shared files matched before launch. The SDK returned the requested
place ID on the device. The screenshots and review expansion check came
from the Simulator. TestFlight build 9 was unchanged. Broader matching,
owner review on the phone and release configuration remain open.

## Five-tab development build — 2026-12-31

Development 0.5.3 (75) includes Map, Feed, Add, Saved and Journal at
`b130ffb`. The build number is a local override. The development app
and its share, notification and widget extensions passed signing checks.

With local fixtures in the Simulator, Saved opened five cafes on Map.
Friends and Journal agreed on both ratings for the same sip. A rating
opened the post, and closing Log a Sip returned to Journal. A friend's
public journal folded and reopened, with replies available in both states.

Build 75 installed over development build 74 on the paired iPhone.
All 53 files compared before launch matched their backup hashes. The
development app launched and its running process was verified. The
separate production app stayed on build 8.

The [linked orders](LINKED_ORDERS.md) and cafe rating contracts are live.
Owner review with friends remains open. There was no TestFlight upload.

Development 0.5.3 (76) is signed locally. The shared detail view, tighter
Feed captions and Activity → Shared passed fixture checks in the Simulator.
All 77 focused native tests passed.

Development build 76 from `cb782da` installed over build 75 on the paired
iPhone. All 53 files matched their backup hashes before launch. The
running development executable was verified. The separate production
app stayed on build 8. Owner testing is pending. No TestFlight upload.

## Saved and Map — 2026-12-30

In the development build, choose a category under My cafes, search or
filter it, then tap Map. The map fits the matching places with locations.
The count excludes cafes without a location and pending removals.
Tap a pin or a cafe card to see details. Back to Saved keeps the category,
search and filters. On small screens or with larger type, use the pins
and the map filter menu.

The selection holds ordered cafe IDs for the current account in memory.
Map looks up those IDs again in the personal library. It drops the selection
on tab exit, account or safety changes, Map search, or choosing a map
filter. The handoff leaves the normal discovery preference intact and
does not require location permission. A private note edited from these
results keeps the cafe's original discovery source.

On the iPhone 16 Pro Simulator, a five-pin selection reported a sixth
cafe without a location. Removing a favorite removed the pin. A separate
one-result search retained its query after returning to Saved, and
clearing the selection restored For You. Owner acceptance is pending.

## Add and share a sip — 2026-12-30

The development candidate puts photos and the drink name together in Add.
Cafe visits keep separate sip and cafe ratings. Review shows them on the
selected cover, above the caption and audience controls. Users can check
who can see their journal notes before saving. Home, recipe and Elsewhere
retain their own requirements and private fields.

The saved receipt opens the [native share sheet](REPAIR_SHARING_STATUS.md#sharing-a-saved-sip).
Receipt is the default. The editor can use every photo from one sip or
a selection, with Prints available for multiple photos and Edge for one
or more. This candidate still needs owner testing on iPhone and has no
TestFlight acceptance.

## Feed, Journal and sip details — 2026-12-31

Friends opens first. Its title menu switches to Your Mix or Everyone
and opens friend management. Search and Activity sit beside it. A post
shows who went, their order and cafe, the photo, caption and each available
rating. Tapping a rating opens that friend's journal at the matching entry.
Tapping the photo opens the selected image. The floating tab bar retains
its selection and tap-to-return behavior.

[Linked orders](LINKED_ORDERS.md) group visible posts from a shared visit
in Friends. Open the group to choose another order. An invited friend can
use Log a Sip or select an existing Friends post from the same cafe. A link
keeps everyone's stars, journals, comments, photos and reactions separate.
Refresh Friends on build 75 or later to pick up the deployed contracts.
Check the Feed bell for pending invitations. These do not trigger a push alert.

Journal shows a separate profile and a card for each recent sip. See all
and the calendar button open the most recent month with entries. A date
filters the cards below the calendar. Returning from detail keeps that day.
Show list groups sips by date. Search includes the owner's own journal
writing and keeps the text off the cards. The existing Archive still offers
bookmarks and map browsing. The account Journal retains its existing
window of up to 500 recent sips, including for calendar and search.

A shared post shows the full caption, social actions and a single journal
that starts expanded. Its header folds and reopens the authorized notes and
criteria together. Less, normal, more and most importance use a down arrow,
no icon, an up-right arrow and an up arrow. Journal visibility and cafe
rating visibility are independent.

Development candidate 0.5.3 (76) uses the same detail layout from
Journal, Feed, Profile, Map, Saved, Add and Activity. Personal views preserve
private writing, hidden cafe scores and tasting responses. Owner editing,
sharing and Log again remain available where supported. Feed brings the
reaction preview and actions closer to a short caption. When space is
tight, Feed fits the portrait preview above the floating tabs where
possible. Full detail preserves the original photo framing.

The paper plane on a friend's post sends a reference to the original
post. In the new candidate, the Feed bell opens **Activity → Shared**.
Received and Sent include eligible earlier shares. Opening a post checks
the current audience. The sender's confirmation records a successful send,
without indicating that anyone opened it. The owner can still use the
native share sheet for their own sip.

Development 0.5.3 (68) retains the pending social-import pilot. The
verified in-place update from build 67 preserved all 51 compared files
before launch. Owner acceptance and TestFlight distribution remain separate.

## Private post imports — restricted pilot, 2026-12-31

[Development build 77](SOCIAL_IMPORT_PILOT.md#confirm-in-the-share-sheet)
continues the five-tab candidate. A repeat share can finish a pending
review inside Mugsy's sheet. A previous confirmation stays confirmed.
Mugsy checks the postal town on a numbered place tag, combines duplicate
evidence for the same listing and offers an address for approval. Distinct
branches are selectable without typing. A live metadata and Maps check
used a simulated model result. Owner acceptance from both apps remains open.

[Build 72](SOCIAL_IMPORT_PILOT.md#confirm-in-the-share-sheet) adds inline
cafe and recipe confirmation, followed by an automatic local library write
and a named receipt when Mugshot opens. The
[server path](SUPABASE_RELEASE_WORKFLOW.md#share-sheet-access) is live
for the private pilot. Build 72 launched on the paired iPhone and the
server issued the app an import pass. One direct TikTok returned an
enhanced result in the sheet but needed a manual address search.
Development build 74 introduced retries with shorter names and dismissal after
the user accepts a cafe. Live acceptance on both platforms is pending.

[Build 71](SOCIAL_IMPORT_PILOT.md#private-imports-in-build-71) accepts
a supported, single TikTok or Instagram Reel in the on-device pilot after
a local owner is active. Share once, dismiss or undo, and return to
Saved → Import for the grouped history. The iPhone resumes unfinished
reads and files verified results on activation. A receipt links to the
actual cafe or recipe. An unavailable post remains a private link.
The [hosted pilot](SUPABASE_RELEASE_WORKFLOW.md#private-social-import-pilot)
is active for one signed-in account under a $10 monthly ceiling.
The grant has no post count or end date. The iPhone confirmed the setting
under Saved → Import. Guests and accounts outside the pilot continue
on device. Two real checks on build 71 reached the owner's library after
review. The accuracy benchmark, device acceptance and TestFlight
remain open.

## Private post imports — development only, 2026-12-27

[Shared posts](SOCIAL_IMPORT_PILOT.md) opens from the iOS share sheet or
Saved → Import. Local evidence can produce a group of cafes and recipes.
A bare link can be kept. A confirmed delayed request resumes in the app.
The [on-device test](SOCIAL_IMPORT_PILOT.md#on-device-public-video-test)
in development 0.5.3 (67) can check eligible public TikTok videos,
TikTok photo posts and Instagram Reels on the iPhone. It needs internet access.
No Mac or paid extraction provider is needed. All three original URL-only
shares reached real frames in the unpaired Simulator. The library retained
two selected cafes, a drink, its linked mix and a separate syrup. A failed
read can leave the original link for another attempt. The direct route is
off by default and excluded from distribution.

[Build 67](SOCIAL_IMPORT_PILOT.md#checking-visits-and-branches-in-build-67) checks for matching branches beyond the first
12 results. In a tour, an early tag and many text frames no
longer cut off later spoken stops at a fixed index. Results
still require checking against the post.

[Build 66](SOCIAL_IMPORT_PILOT.md#reading-names-amounts-and-subtitles-in-build-66) can recover a cafe name from a spoken visit
or separate ingredients and instructions in a continuous
spoken recipe. The private test can use an installed backup
speech model. Check amounts, steps and suggested locations
against the post. Some titles, addresses and quantities are
still missing or incorrect.

[Build 65](SOCIAL_IMPORT_PILOT.md#checking-corrections-and-retries-in-build-65) keeps a partial check visible in Saved and can
retry a paused import. A correction can remove a suggestion
or flag a drink for review. Check the original before relying
on a measurement or a suggested address. Testing on individual
links does not establish support for every public post.

[Build 64](SOCIAL_IMPORT_PILOT.md#checking-directions-and-regions-in-build-64) can keep a step on the last ingredient line. A
public shop name can remain in review after a directory search
turns up only an identically named business in another region.
The town can be wrong or incomplete, especially in a longer guide.
Check the address before saving.

[Build 63](SOCIAL_IMPORT_PILOT.md#checking-shared-titles-signs-and-recipe-cards-in-build-63) can match a spoken reference to a public address
shown in the same scene. The tagged cafe goes to review.
A title or thumbnail can reveal a new warning when a person
shares the same link again. A printed fraction can still be
misread. Check the post before using an uncertain quantity.

[Build 62](SOCIAL_IMPORT_PILOT.md#checking-the-evidence-for-each-recipe-and-place-in-build-62) checks which picture, portion and instruction belong
to each recipe. A clear heading can keep one ingredient from
triggering warnings on every drink. When a printed amount is
uncertain, check the original before using it. A link can still
return a partial result or miss a place. A repeat share can open
a previous receipt without checking the original again.
A second share of an untouched pending link can identify a
new warning. **Update check** applies it. Closing leaves
the earlier check alone.

[Build 61](SOCIAL_IMPORT_PILOT.md#checking-the-address-and-the-serving-in-build-61)
shows the tagged business name alongside a matching listing when
the two names differ. The selected listing determines the saved
name and address. A clearer photo or subtitle can fill in a drink
or call an amount into question. Check every address and ingredient.
Even a recipe offered for quick confirmation can omit a step.

[Build 60](SOCIAL_IMPORT_PILOT.md#reading-coffee-guides-and-recipe-cards-in-build-60)
looks for a shared town in an explicit guide to coffee stops. A
matching sign and spoken visit can suggest a cafe for review. Check
each branch before saving. An unclear quantity on a recipe card can
leave the amount blank. Unavailable audio, short appearances and
unclear headings can still leave a post incomplete.

[Build 59](SOCIAL_IMPORT_PILOT.md#reading-alternate-descriptions-in-build-59)
checks alternate post descriptions for missing text, conflicting
amounts and instructions to leave a place out. A completed read
can suggest a missing measured ingredient for review when the
directions clearly refer to the written drink.

[Build 58](SOCIAL_IMPORT_PILOT.md#checking-visits-and-amounts-in-build-58)
can find another coffee stop when the creator names it in a visit,
a sign or a description. A clear town can help find the branch.
An address can still need review. A measurement that disagrees
with the drink or appears only in a direction can also require review.

[Build 57](SOCIAL_IMPORT_PILOT.md#reconciling-a-caption-and-its-media-in-build-57)
checks the town before presenting competing cafe addresses.
A separate card can supply a missing ingredient or describe a
homemade preparation. Additional measures require review. A missing
link between a serving and a preparation can leave two cards.
An open editor keeps its original ingredients and directions.

[Build 56](SOCIAL_IMPORT_PILOT.md#keeping-a-preparation-with-its-drink-in-build-56)
keeps more unmeasured ingredients and ranges in short lists. A
missing dose or uncertain homemade recipe can require a closer look.
The reader compares the batch in a preview with the finished drink
before replacing either card. A changed quantity, link or instruction
can require review.

[Build 55](SOCIAL_IMPORT_PILOT.md#checking-the-whole-reading-in-build-55)
reads sentences in longer speech segments and checks warnings before
reducing the text. A cafe can appear with its opening hours. A drink
can need review when the creator changes a quantity or uses something
prepared in an earlier recipe. Private review is still necessary for
many posts. A successful read can miss details.

[Build 54](SOCIAL_IMPORT_PILOT.md#reviewing-incomplete-posts-in-build-54)
recognizes more untagged shop names in reviews and on title cards.
It can keep a measured caption for review if a photo or published
subtitle track is missing. A later share of the same post can
recover a useful result while keeping the first pending entry.
An unchanged syrup from a preview can appear once inside the finished
drink. Confirm the serving and the preparation before saving.

[Build 53](SOCIAL_IMPORT_PILOT.md#reading-cards-and-addresses-in-build-53)
checks separate ingredient labels and amounts, ordered photo
instructions, repeated headings and homemade recipe links. A cafe
pin can sit beside a drink. Numbered addresses stay local during
automatic place searches. Updating an early suggestion still requires
confirmation when a printed street narrows the choice of branches.
When a transfer fails after the page identified the post, retrying
keeps the same post and creator. A usable partial result can go to
Saved → To review. A link with no reliable details stays a link.
All nine links yielded suggestions in the build 53 Simulator check.
In a separate test on unfamiliar fictional posts only seven of
30 relevant posts had complete results. Four tagged venues surfaced
but only two of 20 untagged venues did. One incomplete drink qualified
for automatic saving in the test. These are development observations.

[Build 52](SOCIAL_IMPORT_PILOT.md#separating-recipes-in-build-52)
checks repeated portions before adding a second recipe card. A
different title alone may describe how someone uses a batch. The
development reader can still miss ingredients, steps, places and
links between recipes. In the first independent check of build 52,
16 of 40 relevant posts had complete results. Nine URL-only shares
returned suggestions in the Simulator.

[Build 51](SOCIAL_IMPORT_PILOT.md#reading-the-whole-post-in-build-51)
combines writing, place tags, subtitles, pictures, signs and on-device
speech when available. Early results can expand into several stops or a
linked recipe. **Save when ready** continues in the same library when
the app opens. An unverified address, incomplete recipe or disagreement
can stay in Saved → To review. The source can withhold material and
recognition can miss or misread details.

Development 0.5.3 (51) installed and launched over build 50 with 51
compared files unchanged. The isolated iPhone reader returned suggestions
for five TikToks and two Reels. One Reel produced an extra recipe card.
In the Simulator, a confirmed cafe and component survived relaunch and
repeat sharing. A longer tour expanded in private review. Direct shares
from the two social apps and owner acceptance remain separate checks.

[Build 50](SOCIAL_IMPORT_PILOT.md#city-tags-and-cafe-filters-in-build-50)
can pair a tagged city with a shop name in the caption, on screen or
in narration. A single matching coffee shop in Apple Maps still needs
confirmation. The Simulator recovered one previously missed TikTok,
showed the name on screen and saved the chosen address to Want to Try.
The isolated iPhone reader found the same address. Build 50 installed
and launched in place after 51 compared files matched. The owner's
native TikTok share and review of Saved remain open.

Saved → Cafes has independent filters in Favorites, Want to Try and
All Cafes. Search and filter by city, visits, personal score or saved
details. The filter sheet previews the result count before applying.
The choices stay local to the current view and clear on account change.

[Reel locations and feedback](SOCIAL_IMPORT_PILOT.md#instagram-locations-and-share-feedback-in-build-49)
use the public business or a tagged city with a pinned caption address.
The Simulator found one cafe from a Reel URL, matched the street, kept
the confirmed listing after relaunch and recognized a repeat share.
**Save when ready** waited for a location choice in Saved. A synthetic
Reel test found a cafe from the business tag alone. The isolated iPhone
reader matched the same address. Build 49 installed and launched in place
after 55 compared files matched. Mugsy moves during reading and reacts
to confirmation. Haptic choices passed logic checks.
The owner still needs to assess the physical feedback and native handoff.

For a [tagged TikTok cafe](SOCIAL_IMPORT_PILOT.md#tagged-cafe-review-in-build-48),
the sheet can show a business name and the Maps listing at the tagged
address while the phone checks the movie. The listing needs confirmation.
The Simulator saved one cafe from a link that previously returned two
sentences, retained it after relaunch and recognized a repeat share.
A separate iPhone reader check found the same one address. Build 48
installed and launched in place after 55 compared files matched.
The owner's native share and broader accuracy checks remain open.

Four [additional TikToks](SOCIAL_IMPORT_PILOT.md#tiktok-recipe-recovery-in-build-47)
had failed on the owner's iPhone. In the updated Simulator extension all
four reached review from their links. The test library saved four drinks
and seven components. Four prior bookmarks also recovered in Saved.
Reconstructed recipes require a person to confirm the details.
An isolated iPhone test with the same reader also found all nine
recipes and both linked preparations. Build 47 installed and launched
in place. All 54 compared files matched before launch. The owner's
native TikTok retest remains open.

Build 46 installed and launched in place on the owner's iPhone.
All 54 compared files matched before first launch. With the Mac reader off,
an isolated share extension checked three ordinary URLs, including a cafe
sign and a spoken recipe step. A unique branch name matching the sign can
lead the list without being selected. The installed extension and Saved
both offered the missing branch in the existing review. The [test record](SOCIAL_IMPORT_PILOT.md#branch-review-on-iphone)
separates these checks from acceptance in the source apps.

Two TikTok shares and one Instagram Reel delivered links alone in the
[build 36 iPhone checks](SOCIAL_IMPORT_PILOT.md#iphone-share-checks).
The [paired Mac test](SOCIAL_IMPORT_PILOT.md#paired-mac-test) retrieved all
three movies. On build 42 the iPhone received replies for both TikToks.
The owner saw a checked six-ingredient, two-step component after sharing
the Instagram Reel. A visible review does not establish a library save.
Development build 43 added a separate test for public Reels and TikTok
videos the owner actively shares. The Mac starts with no post list.
The owner shared a new TikTok. Its first recipe included promotional
lines. After build 44 launched in place, readback found one copy of
that earlier drink. Build 44 can offer a corrected version for review.
All four URL-only Simulator shares passed. The new drink had nine
ingredients and six steps. Physical acceptance of the correction,
the controlled device matrix, reliability on other posts and production
activation remain open.
Normal Maps and website entry remain.

## Recipe library and daily Home logging — 2026-12-21

> Earlier behavior. For the current development preview, see [Saved recipes and Home](HOME_RECIPES_IMPLEMENTATION.md#saved-recipes-and-home-in-add).

The [native development preview](HOME_RECIPES_IMPLEMENTATION.md) adds
Saved → Recipes, ingredient exploration and a visual drink builder. The
same library opens from Journal and Home. Add → Home now supports a name,
the last drink and a favorite. Review comes before the private save or
optional post. The older setup-first route remains the distribution default.

Simulator input fixtures establish the handoff for the tested payloads.
Real social app behavior, owner acceptance, a hosted migration and TestFlight
delivery are separate open gates. An unreadable link can still be kept.

## Native design review — 2026-12-12

The small Quick Sip widget opens Cafe. Medium keeps Cafe, Home, Repeat
and Camera. The share extension shows who can see a cafe added to a list
and keeps the note private. Ready to import confirms the local request.
Opening Mugshot allows the existing coordinator to process it for the
matching account. If the list becomes unavailable, the first recovery
action reflects whether Want to Try was selected. Not now leaves the
request queued.

Before the first response, Feed, Journal, lists and the cafe library
identify the loading section for assistive technology. The cafe library
keeps its cached places visible during refresh. Retry text and the action
scale independently of the loading state. The form and navigation actions
keep their original validation and confirmation logic.

Feed, Saved and Journal scroll above the dock. Map uses the full height.
When a session cannot be verified, Retry stays above the current tab. At
large accessibility sizes, Session issue and Reminder issue open their
complete messages. The entire safety row opens Review. Multiple notices
can scroll within the top 40 percent of the available height. Switching
tabs and clearing a notice leave the current tab usable. The account
service still owns restoration.

First launch ends with account choice on the eighth live page. The Friends
explanation includes profile publication. Sign-in keeps the provider and
email choices together. The username preview shows how the name is formatted.
Availability is checked on submission. The guest merge explanation covers
local Home data and saved cafes. The additional signed-in tour is inactive
outside design QA.

Sign-in and password recovery keep the Next key for moving between
fields. Done dismisses the keyboard without submitting. In account
verification this leaves the password and locked account in the sheet.
Cancel still closes verification. Setup and Edit profile lead with the
required name and username. The full input border accepts taps. A
filled field keeps its accessibility label.

Profile separates identity, public counts, favorite cafes and posts. Selecting
a profile photo still starts its update immediately. Save profile applies the
other edits. The Favorite Spots editor explains what appears publicly before
saving. Unavailable profile sheets have a Done action. Share previews identify
the selected output and explain what leaves Mugshot. The Taste Passport
setting remains separate from sip visibility. Local verification uses
synthetic profiles and artwork.

People leads with requests, preserves the Search field and explains why
someone was suggested. Private invite links are distinct from public profile
links. Activity groups its message, unread indicator and time in one row.
The device badge still counts social activity only. These presentation changes
were checked locally without creating an invitation, opening Contacts,
sending a message or delivering a notification.

A pending recommendation identifies the friend and keeps the selected
person and note fixed until the result. A timeout prompts a delivery
check before resending. An unavailable reaction count stays unknown.
Blocked Accounts keeps each handle with its Unblock action.

Settings keeps both account shortcuts, two independent notification groups,
private export details and the existing verification step before deletion.
Data and Cloud Health describes this device's work and read failures.
It cannot confirm remote freshness. Audience Defaults includes older Friends
posts in its explanation of profile visibility. Friend Discovery shows
unavailability on a failed read. Live preference changes, deletion, export,
notification delivery and privileged moderation are outside the local run.

Content Status explains what Mugshot checks. Reviewers see the full
action and who receives the result. The content owner can read a reason
for rejection. A report receipt shows the status. Enforcement reasons
and appeal results can reach the affected member. The isolated preview
uses synthetic cases without access to a moderation service.

Journal pairs each drink with its place and photo, then gives the caption the
full reading width. Review shows the audience and separate raw note setting
before the score details. The save action identifies the audience, retry or
remaining post-publication work. The receipt shows what was saved. Friends posts
can appear on eligible public profiles and stay out of Everyone Feed.
The first-save notice names the action and identifies an existing profile
opt-out. Raw note applies to the sip and place notes together. Its audience
can match or narrow the selected sip audience. Private Home make notes
stay separate.

Edit on Review can change the drink or place, or open the score editor.
Add my own sits beside the suggestion count for both sip and place.
Cancel in the criterion alert leaves the editor open. Done returns to
the same Review. Cancelling a new cafe choice keeps the original cafe.
Scrolling past Add and Rename leaves both prompts closed. On large
accessibility settings the audience summary sits above the publish
button and stays in its accessible name.

For a signed-in member, Pour another one uses the cafe visit audience
once the added sip joins it. An earlier Everyone visit can make a sip
public even with Private selected. Review warns about this and offers
guidance on starting a separate sip. The receipt distinguishes a selected
audience from the last matching saved result. The
[underlying rule](audits/native-redesign-2026-12-12/README.md#additional-cafe-sip-audience)
remains a privacy decision. Local previews and a read-only comparison of
function definitions do not establish signed-in acceptance.

Elsewhere requires a setting name. The setting score and precise location
are optional. The receipt points to Journal. Recovery counts interrupted
saves and reserves Finish for a fully confirmed set. Review lists the
outcome by sip and reports any that still need a check.

Home keeps the setup and quick log paths distinct. The Journal library
retains recipe versions, linked preparations and resumable makes. My make
separates the private note from the state of a separate post. Attachment
review shows the current audience and what publishing would change for this
version. A new post starts with Friends. An existing draft can keep a
different selection. Full details can expose the saved instructions
to Everyone even when the recipe in the post is Private. A Friends
approval leaves an already public version public. Review names both
decisions. [Attachment scope](audits/native-redesign-2026-12-12/README.md#two-recipe-audiences)
covers the service definition and local verification boundary.

Recent sips identifies a private Home make and shows the state of a
separate post when applicable. The profile count still counts sip posts.
Opening a make goes to My make in Home. The active library resolves the
identifier. A missing make shows Make unavailable.

Archive covers account sips. Searching can match the owner's note without
showing it on the row. A pending bookmark change keeps the prior selection
until confirmation. Reflections opens the current month. The share image
uses the period, favorite and counts, which can include Private sips. The
companion text uses the period and headline. Individual notes, photos and
tagged people stay out of both. The separate year preview remains Debug only.

The Weekly Pour uses a shorter footer, adaptive chapter layouts and a
separate photo retry control. The private recap counts all eligible memories.
The share preview starts with Private counts excluded. It can only pass
dates and aggregate counts to the exported image.

Feed and detail separate the drink and place from the photograph so the
text remains readable regardless of crop. A photo-free Feed post keeps the order and caption
together without reserving a photo frame. A photo’s accessible area follows the crop. Loading has a
separate label. Denial and a failed download share the same unavailable
state to avoid disclosing the cause.

Editing an existing post keeps the audience near the
caption and shows the separate journal restriction. Local edits change
this device’s copy. The local form explains that boundary and why an empty
caption prevents saving. Both forms keep input on failure and show the error
below the toolbar. Audience and distance pickers give the selected value
a full line when larger text would squeeze the two columns together.

Map and Choose a cafe share a search field with a separate Clear button.
Review distinguishes a failed tag search from a search with no matches.
Only Done applies the selection. Recipe permissions and the sip audience
are separate decisions on the same review screen.

Map keeps a browsing area above a short cafe sheet on compact-width phones
at standard text sizes. Search and location education keep manual search
available. With location off, the center control offers search guidance
and stays in place. At larger text sizes, Ratings opens the full key
and Map issue opens the error beside Retry. Recent places keep the
first cafe name visible above the keyboard.

Saved shows cached results during recovery. Only the current
Undo can keep a removed cafe temporarily visible. A private cafe note
explains the existing Want to Try side effect before submission. A cafe
reflection can load or fail independently of the personal sip average.

List editing shows who can open and change a list. A new list still
starts private. If publication fails, a private copy could already
exist in Saved. The editor preserves the submitted values. Transfer
requires a separate confirmation and an accepted collaborator with
a user ID. A long error opens from Transfer issue.

For an existing list, the publication call after a Friends or Invited
only request can return Private. The editor warns before Save.
The detail shows the returned audience and flags a mismatch, even if
the list has a note. Choosing Public asks to turn on comments. Moving
away from Public can revoke the link. The service sequence remains
unchanged. See the [catalog comparison and limitations](audits/native-redesign-2026-12-12/README.md#saved-list-visibility).

A list summary can include counts before individual cafes or people
are available. The empty illustration is for a loaded list with zero
cafes. A failed lookup and a search without matches have different
messages. Can view is the default invitation role. Dismissing the
picker while an invitation is pending keeps the response with the list.

The public list keeps a confirmed Follow and a newly refreshed comment
when an older read finishes. A missing list can still offer Reload while
showing a Follow receipt or a sign-in prompt. An older response cannot
dismiss a newer action error. Pending comment text stays intact until a
successful response. A confirmed addition or deletion followed by a
failed read offers Reload without repeating the change. The evidence
uses synthetic people and local responses.

Central Add starts fresh. Quitting on a receipt before Done can leave a
resumable copy. Journal labels it Also in Journal when a loaded entry
matches the same sip and owner. Resume draft can still open the review
screen for that copy. The [native review](audits/native-redesign-2026-12-12/README.md)
records the local duplicate check. Service behavior and release holds are
unchanged.

## Mugsy reminders — 2026-11-25 candidate

The new native controls and shared optional-notification policy are implemented
as a release candidate. Mugsy uses separate consent, reviewed copy, account-level
pacing, private Home completion signals and exact reminder destinations. Missing
backend support keeps delivery unavailable instead of pretending a save succeeded.
[Current contracts, evidence, and remaining gates](MUGSY_REMINDERS.md).
Production engagement sending remains gated by shadow observation and explicit
launch acceptance; source presence does not establish delivery or retention lift.

## The Weekly Pour — 2026-11-24

Journal now offers Week in review as an owner-only native story built from the
latest completed Sunday-at-6-PM week. It adapts to quiet, one-sip, unrated and
photo-free weeks and includes moments, standout sip, recorded places, repeat
orders and a keepsake when the data supports them. Current Mugsy artwork and
brand tokens supply the visual direction recovered from the original prototype.

The archive loads its own explicit weekly interval. Sharing has a separate
preview with dates/counts only and excludes private memories by default.
Account changes invalidate the story and sharing. This is a client feature;
no new push delivery, backend deployment or TestFlight build is claimed.
[Plan, data contract and exact verification state](WEEKLY_POUR.md).

## Brand imagery and Mugsy catalog — 2026-11-24

Five new photographic-style brand scenes and 18 controlled Mugsy poses are
implemented as native resources. The typed pose catalog drives the existing
scene families and offers both shared native geometry and static generated
artwork; six new accessories, a barista apron, and two arm articulations expand
the original rig. The master, palette, and seven protected native shapes remain
fixed. [Identity and use](brand/identity/README.md) and
[verification](brand/VERIFICATION.md) record source and local evidence.

The brand kit is now 1.1.0. Existing native image names remain compatible; no
user photos, notes, persistence contracts, permissions, or backend data changed.
Native baked onboarding composites were not rewritten and are excluded from
the current brand imagery. No iPhone installation, TestFlight action, or
production marketing-site deployment is claimed by this change.

## Interrupted post repair candidate — 2026-10-23

The owner's current cafe post was verified incomplete after an initial server
timeout and interrupted three-photo recovery. The client patch checkpoints
individual uploaded photos, resumes only unfinished work, bounds network waits,
and lets an active publication continue through a brief inactive transition
under iOS's finite background allowance. Account changes and lease expiration
still cancel work safely. The private pending post retains its selected audience
without exposing partial media or creating a second post.

The existing development app's normal retry subsequently completed the same
post with all three photos and its originally requested Everyone audience;
production state confirmed completion and the local pending queue is empty.
The source candidate passed all 13 full-static checks and 18 focused iOS 27
Simulator-hosted recovery tests. Runtime verification and patch delivery evidence
are kept in the [incident audit](audits/UPLOAD_PUBLICATION_INCIDENT_2026-10-23.md).
The original app's recovery does not establish that the patch has been installed
or physically accepted.

## National Coffee Day alpha notification — 2026-09-29

The owner-approved one-time greeting was submitted to all six active production
iOS installations whose accounts had push enabled. APNs accepted all six alert
requests (HTTP 200). The owner's lock-screen screenshot physically confirms
display on one production iPhone; display on the other five and notification
taps were not observed. The approved message asked people to open Mugshot and
publish a Sip. The generic notification contains no composer route. It expires
at midnight Eastern on September 29. The temporary server function and its two
temporary secrets were deleted and verified absent after the send. No TestFlight
build or database schema changed. See the [notification record](NOTIFICATION_SYSTEM.md#one-time-national-coffee-day-alpha-nudge--2026-09-29).

## Backend trust gate accepted — 2026-09-25

Production and this repository are aligned at 182 migrations. The deletion
acknowledgement repair (`20260925200700`) passed a focused hermetic check, all
66 hosted SQL contracts, and a completed disposable QA deletion with repeated
acknowledgement. Data-less QA also passed Auth, Data API, Storage, People,
publication, export and access checks. Both paid QA branches were deleted. A
completed physical backup and exact one-migration dry run preceded production
deployment; protected user, cafe, visit and Storage counts and fingerprints
were unchanged.

Read-only production checks found one later completed Friends cafe post for
the previously affected account, with linked media and friend-authorized
post, profile and media access. The owner said they believe this was the
protected Retry. The backend gate is accepted with that provenance uncertainty
recorded: telemetry did not capture the Retry, and an affected-device reopen
was not observed. iPhone and TestFlight launch gates remain separate.

## Cafe publication recovery repair production-configured — 2026-09-24

Production telemetry identified a server-contract defect behind a tester's
repeated **MugShot still needs to finish** state. The account is active, but all
14 publication attempts stopped while creating its cafe. Supabase recorded the
same cafe row-level-security failure and contains no visit or uploaded object for
the account. The unfinished Mugshot therefore remains protected only by the
account-scoped local draft/outbox; there is no completed remote post to clean up.

The forward repair is implemented in migration
`20260924153000_repair_cafe_insert_returning.sql`. It makes cafe admission
visible to the same `INSERT ... RETURNING` statement without widening catalog
reads or changing account eligibility. A focused hermetic regression proves the
submitter receives the inserted cafe while another authenticated account cannot
read that unverified row. All 66 hosted SQL contracts passed on the disposable
181-migration branch. Production advanced from 180 to 181 migrations after a
completed physical backup; protected row fingerprints, visit and Storage counts,
and bucket visibility were unchanged. A rolled-back check using the affected
account's authorization context passed and left no fixture. The paid branch was
deleted. Build 8 and TestFlight are unchanged; its protected local submission
can now finish through Retry.

## Home Sip V3 implemented in source — 2026-09-18

Central Add > Log a Sip > Home now stays inside the full-screen production
composer and opens a setup-first path. Users can choose a usual, recipe, method,
or free setup; follow optional adaptive guidance; capture the finished sip; use
the same Sip reflection UI as Cafe; and save a private result before deciding
whether to share. A visible Already made it shortcut preserves two-surface quick
logging and can save without a rating or photo.

The preparation catalog now spans coffee, matcha, hojicha, tea, components,
complete drinks, and custom methods with native Mugshot vector identities.
Targets and actuals stay separate, long preparations resume from timestamps,
and selected recipes never force guidance. Saved attempts support clean repeat,
next-time notes, comparison/history, save-as-recipe, and optional immutable
recipe updates after the attempt is safe.

Sharing uses the existing Review Mugshot and completion spine. It creates a
stable publication draft from the saved attempt, requires the existing score,
caption, media/Mugsy, and audience standard, and offers version-specific Full
details, Name only, or Do not attach controls. Private notes, next-time notes,
local paths, inventory, and nested component instructions stay private.

The changes are additive to the existing versioned Home workspace and need no
new Supabase migration. Generic app/test compilation and the focused iOS 27.0
runtime gate pass: 30 of 30 Home workspace tests, setup-first central routing,
and the full two-surface unrated/photo-free Quick Log save. Broader guided,
accessibility, recovery, physical-device, and TestFlight acceptance remain
separate evidence gates; TestFlight 0.5.3 (8) is unchanged. iOS 26.3 is not a
fallback for this candidate.


## Central Home entry enabled for owner QA — 2026-09-17

Current source removes the temporary Home placeholder gate. Central Add > Log a
Sip > Home now opens the unified Home quick log, and Journal > Home retains the
full My makes / Recipes workspace. The change does not migrate or rewrite Home
data and does not alter the production backend. TestFlight 0.5.3 (8) remains the
previous distributed artifact with the placeholder; a replacement has not been
uploaded or assigned. The signed `co.mugshot.app.dev` candidate compiled,
installed, and launched on Joe's iPhone; hands-on Home acceptance is in progress.

## TestFlight 0.5.3 (8) battery patch — 2026-09-16

Build 8 keeps marketing version 0.5.3 and packages both battery remediations for
replacement TestFlight distribution. It also restores regular-weight Feed and
detail captions, restores the personal Map legend title to **Your ratings**, and
temporarily routes central Add > Log a Sip > Home to a **Home is under
construction** placeholder with a return to cafe logging. Existing Home/Recipes
data and Journal collections are preserved.

The source changes and build-number increment are implemented. Focused Simulator
checks passed for the Home placeholder, its return-to-cafe action, the personal
Map legend, and caption presentation policy. The signed build-8 Debug candidate
also built, installed, and launched on Joe's connected iPhone. The Release
archive and local App Store Connect export passed. Xcode Organizer uploaded the
build at 4:32 PM EDT, App Store Connect completed processing, and build record
`db5a2bb5-697c-40e6-9617-d8ba48825167` is `Testing` for Mugshot Team and Alpha
Friends. The battery-focused testing notes were published with automatic tester
notifications enabled. Hands-on TestFlight acceptance remains pending. No
Supabase environment, schema, production data, or App Store release changed.

## Battery and thermal remediation release hold — 2026-09-16

The confirmed build-7 location lifecycle defect is remediated in current source.
Continuous best-accuracy updates now belong only to the visible Map while its
scene is active. Permission transitions and cafe search use one-shot requests,
manager teardown stops standard updates, and inactive scenes stop Map updates.
Opt-in nearby reminders retain region behavior while skipping empty and unchanged
configurations; significant-change monitoring requires Always authorization and
at least one eligible saved cafe. Visit and Home recovery tasks cancel on
inactivity and resume from durable state after activation.

Physical instrumentation also caught a new source-only regression introduced by
battery-remediation commit `038aad5`: successful Home recovery called itself
again with no pending work. On the signed development build, that produced 119
Home/Supabase synchronization starts in about 15 seconds, all with zero pending
operations and zero photo transfers. The recursive completion call is removed.
Home recovery now runs once for account/foreground/network eligibility and once
for each real non-nil pending operation. TestFlight 0.5.3 (7) predates this
recursive call; the loop is not evidence for the original build-7 incident.

Current source also contains a privacy-safe physical profiling layer. Debug builds
emit transition-only signposts and bounded counters for lifecycle, thermal and
power state, network availability, location ownership and delivery, nearby-reminder
wakes, recovery, Home synchronization, and visit-photo transfers. MetricKit stores
at most 20 protected payloads locally in the Debug app container. Coordinates,
content, identifiers, filenames, URLs, and error descriptions are excluded; Release
recorders are no-ops and no diagnostics are uploaded.
The physical Debug product and executable are named `MugshotDiagnostics` so
Instruments can distinguish them from the simultaneously installed production
app; bundle identities and Release packaging are unchanged.

Tier 4 evidence is green for the implemented foreground fix. Generic Debug
app/test compilation and hermetic backend contracts passed; 17 distinct focused
location/reminder/recovery/diagnostic tests and one permitted-location repeated-tab
UI test passed on an iOS 27 Simulator. The new regression test requires exactly
one Home recovery pass per trigger. The optimized Release build also passed and
its binary contains none of the diagnostic event or MetricKit storage strings.

The signed instrumented development candidate built and installed as
`co.mugshot.app.dev` on Joe's iPhone 16 Pro without replacing `co.mugshot.app`.
Physical Power Profiler, Time Profiler, and Logging captures launch the intended
development process and are symbolicated. Before the Home-loop fix, settled
seconds 6–20 contained 1,250 one-millisecond running samples, about 8.9% of one
core, and roughly 115–125 KiB of continuing network traffic every five to six
seconds. After the fix, the same interval contained 3 samples, about 0.02%, and
zero network bytes. Logging recorded one Home synchronization rather than 119.
Both short Power Profiler captures remained nominal thermally. The location-energy
interval was also shorter after the fix, but the warmed location cache makes that
difference uncontrolled and it is not attributed to the Home change.

Owner physical acceptance then passed the first charging and Map-to-lock battery
check on the fixed candidate. With Mugshot open, the displayed level rose from
37% to 53% during ten minutes plugged in. It remained at 53% across a 30-minute
unplugged interval consisting of two minutes on Map followed by a locked phone.
The original failure-to-charge symptom did not recur. This is one physical arm,
not a matched control; displayed percentages are coarse and device temperature
was not reported.

A matched force-quit control, movement, reminder-on/off, media retention,
interrupted upload, explicit thermal observation, and repeated extended-discharge
acceptance remain open. TestFlight 0.5.3 (7) still contains the original location
defect; build 8 is the distributed replacement. TestFlight distribution changed,
but no Supabase environment, production data, or App Store release changed. See the
[original audit](audits/BATTERY_THERMAL_RUNTIME_AUDIT_2026-09-16.md) and
[instrumented validation](audits/BATTERY_DIAGNOSTICS_VALIDATION_2026-09-16.md).

## Native Home and Recipes — 2026-09-16

The complete native Home/Recipes plan remains implemented and
production-configured. Its contract remains deployed through
`20260916020417_home_recipe_http_conflicts.sql`; the shared production database
is now aligned at all 179 repository migrations through
`20260917204208_people_discovery_foreign_key_indexes.sql`. The explicit
stored-off flag remains a rollback switch and does not remove saved recipe or
journal data.

Build 8 historically gates central Add > Log a Sip > Home with an
under-construction placeholder. Current source supersedes that client behavior
with the unified quick log. The Journal collections and stored Home/Recipes data
remain available; neither behavior deletes, migrates, or rewrites Home content.

The source includes template-first progressive recipe creation, two-surface quick
logging, espresso/pour-over/cold-brew guidance, flexible components and drinks,
exact-version linking, custom fields, immutable history, comparison and repeat,
discovery/adaptation, private-save-first posting, explicit attachments, durable
recovery, private media synchronization, owner export, and conflict review.

All 65 SQL contracts passed against an isolated 177-migration database. Real
Auth/API/Storage transport plus all 21 Home model/store tests passed on iOS 26.3.
The complete connected journeys and largest Dynamic Type route pass. The synthetic
branch was deleted after acceptance. The live cutover preserved every recorded
content fingerprint, row count, Storage object count, and bucket visibility value.
All 22 focused Home tests pass with the activation behavior, and the signed Debug
candidate is installed, launched, and running on Joe's iPhone. Hands-on and
TestFlight acceptance remain owner-promoted gates. See
[implementation and acceptance status](HOME_RECIPES_IMPLEMENTATION.md).

## Zoom-adaptive Map pins — 2026-09-14

The Map tab represents each located cafe as an individual travel pin at every
camera scale. Pins retain their rating-band color and geographic coordinate as
the camera moves. Their visible head scales continuously from 7 points at world
scale to 30 points at neighborhood scale, while the annotation keeps a 44-point
interactive target. Rating text appears only at close scale and uses separate
reveal and hide thresholds to avoid flicker during small zoom adjustments.

The Map updates the artwork of visible annotation views during camera movement;
it does not replace cafe annotations with clusters or regional cards. Canonical
cafe deduplication, score projections, the ratings legend, cafe-detail routing,
and accessible score descriptions keep their existing contracts. Profile maps
retain their separate Profile-only individual-pin presentation.

Local verification passed the Tier 3 full-static gate (12 passed, zero failed,
one optional skip), 14 focused Map tests, and a Simulator interaction test that
captured neighborhood, city, and world states and reopened cafe detail from a
pin. The same Debug candidate was installed and launched on Joe's connected
iPhone. Physical visual acceptance and TestFlight acceptance remain separate
pending gates.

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

## TestFlight feedback follow-up candidate — 2026-09-14

The 14-report follow-up is implemented on
`codex/testflight-feedback-followup` while keeping marketing version 0.5.3. It
uses Apple's standard still-photo camera, completed-Mugshot personal Map
averages, individual Profile cafe pins, bounded per-record publication recovery,
normalized Instagram destinations, canonical cafe actions, Feed photo paging,
published caption presentation, structured Sip/Cafe/Setting journal headings and the
approved Feed copy.

On this day and Weekly reflection reminders are opt-in and require a new explicit
save before delivery activation. The client reports its current IANA timezone and
destination capability. The backend stores a private occurrence queue and
per-installation receipts, evaluates local schedules every five minutes, and
revalidates preference, master push state, account, target ownership,
eligibility and installation immediately before sending. Push copy contains no
caption, journal text, cafe name or photo. Migrations `20260914191634` and
`20260914204700` plus the `deliver-reflections` worker are deployed. The latter
bounds the deterministic APNs collapse identifier to 47 bytes. The server
delivery switch migrated off, then was enabled after database, worker and
APNs-configuration health checks.
At activation there were zero delivery-active preferences, occurrences or
deliveries, so only a future explicit compatible save can enter the queue. The
20:40 UTC scheduled dispatch returned HTTP 200 with zero enqueued, claimed, sent,
failed or cancelled work, and the queue remained empty afterward.

Focused Swift, worker and isolated database contracts pass. The consolidated
Simulator session exercised Feed paging and cafe routing, Profile pins, personal
Map scores and explanation, structured journal headings, recovery Review and dock
stability. Physical camera capture, visually observed APNs delivery and
replacement-TestFlight acceptance are still pending and must not be inferred
from local checks.

## TestFlight 0.5.3 (7) — 2026-09-14

Build 7 keeps marketing version 0.5.3 and contains the current merged product,
moderation, sharing, regression-repair, reaction, and explicit-profile-identity
work. The exact candidate compiled, installed, and launched on the booted iPhone
16 Pro Simulator and on Joe's connected iPhone. The exact `main` source at
`bead2de` then passed the Release archive gate, uploaded successfully, completed
App Store Connect processing, and entered `Testing` for Mugshot Team and Alpha
Friends, including 12 external testers. The 90-day testing window is active. No
App Store release was submitted. The owner set the standing beta **What to
Test** copy to `Welcome to Mugshot`.

## Explicit profile identity setup — 2026-09-14

The next candidate no longer treats a collision-safe signup username as the
account owner's chosen public handle. Production evidence showed that affected
accounts reached the existing setup screen, but its prefilled generated value
could be accepted unchanged. The new profile contract records explicit username
confirmation separately, reopens setup only for accounts still matching the
exact legacy email/account-ID placeholder pattern, and changes no username or
other user-selected profile value during migration. New and affected accounts receive an empty
**Choose your username** field; setup-state failures show Retry and Sign out
instead of silently entering the app. The server also rejects an unchanged
generated placeholder submitted by an older client. After identity and optional profile media,
bio, location, favorite drink, Instagram, and website, an optional second step
reuses the existing protected Favorite Spots editor for up to three cafes.

Implemented on `codex/profile-setup-username-confirmation`; production migrations
172–173 are configured. The production username fingerprint remained unchanged
across all 18 profiles, while the eight exact generated-placeholder accounts now
require a choice. The additive confirmation backfill advanced the standard
`updated_at` bookkeeping field on already-confirmed rows; no user-selected profile
value changed. Full-static passed 12/0/1, with only optional `pglast` skipped, and
the focused profile contract passed. A signed Debug build then compiled, installed,
and launched as `co.mugshot.app.dev` on Joe's connected iPhone. Interaction with the
reopened setup path remains owner acceptance because Joe's confirmed account does
not trigger it.
Existing intentional usernames and permanent readable-link aliases remain unchanged.

## Reaction presentation follow-up — 2026-09-14

Full-post reaction totals now sit in the action row before Save. Yummy uses a
coffee mug icon throughout the native reaction controls and people viewer.
Presentation-only follow-up; reaction data and sharing behavior are unchanged.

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


## Current moderation amendment — 2026-09-14

Production now uses synchronous server-side blocked-term validation for shared text
and report-driven human moderation for photos and other shared content. OpenAI
provider execution is removed, its worker endpoint returns 410, its schedule is
retired, and its five server configuration secrets are removed. Migration history
is 170. Existing reporting, retry deduplication, block enforcement, operator alerts,
review decisions and appeals remain. The five initial English rules target explicit
threats, exploitation and slurs; they are a narrow blocklist, not semantic analysis
or a guarantee of App Review approval. Private journal text remains excluded.

The transition preserves prior provider evidence in sealed receipts, retains actual
flags and human restrictions, and labels technical waits `reactive_policy_transition`,
not a successful photo screening. Original posts, photos, audience selections,
profile hides, blocks and all 72 checked data tables were unchanged by the cutover.
Amanda's historical Friends Matcha post remains public under the separately approved
restoration policy. Two missing photo references are preserved; this change does
not recreate missing files.

The native profile grid now offers long-press **Hide from my profile** on authored
and tagged posts, with Undo after a successful save. Tagged posts also retain
Remove my tag in that menu. The inline tagged-card ellipsis is removed. Hiding is
profile-specific and does not delete a post or alter another person's profile.
The existing detail control remains an additional route to show a hidden post.

Verification: isolated local/reactive SQL contract passed (validation rollback,
Private withdrawal, real-decision preservation, no dispatch, protected rules);
historical profile visibility contract passed; four human-review media tests passed;
Debug iPhone compilation passed. Production verification reports 143 sharing-allowed records, zero pending/service
issues and zero Private-post jobs; the original human review event is preserved.
The dev build was installed and launched on Joe’s iPhone (0.5.3 build 6); long-press
interaction awaits owner acceptance. Public disclosure builds passed. No TestFlight or App Store submission.

## Earlier implementation evidence (superseded for moderation)

The sections below document earlier repair work. Their descriptions of active
OpenAI screening are historical; the amendment above is the current behavior.


# Current product status

> Current repair: [Repair and sharing status](REPAIR_SHARING_STATUS.md) supersedes
> the earlier delivery and acceptance statements below for moderation, Friends
> publication, profile sharing and the reported native bugs. Those earlier
> checkpoints remain evidence of the previous candidate, not this repair's acceptance.


Sprint 1 is staged on production for the owner's real-account dev-build test.
Readable profile links, screening/review and updated server contracts are deployed.
The signed dev build 0.5.3 (6) is installed on the owner's iPhone, configured for
production; the real feed and photos visibly loaded. No TestFlight upload or
App Store submission was performed. Owner acceptance with real data is pending.

The atomic update preserved all 72 original tables, including 80 posts and all
notification text. All 331 Storage objects remain. Encrypted photo-byte recovery
and an isolated typed database-data restore (72 tables / 6,036 rows) passed.
For compatibility with existing installs, original bucket visibility remains:
legacy profile/visit buckets are still public; the Private bucket stays private.
The final bucket-privacy cutover awaits compatible-client distribution/adoption.
New native/web readers use caller-authorized signing.

OpenAI sharing choices were reloaded and verified Disabled before activation.
Screening is enabled; existing shared revisions retain their audience visibility
while pending, and Private visits have zero screening jobs. Joe's creator account
has founder review access. Scheduled deletion worker HTTP 200 is verified.
PostHog erasure remains disabled pending its prior provider verification; real
Apple revocation remains unverified. Do not test account deletion on the owner's
real account as an acceptance shortcut. All disposable QA branches are deleted.

Current evidence: [Sprint 1 tracker](SPRINT_1_TRACKER.md) and
[staged rollout](SUPABASE_RELEASE_WORKFLOW.md#staged-production-owner-test--september-14).

## Release baseline

Mugshot is a native SwiftUI social coffee journal distributed through
TestFlight. `main` includes the Home Workbench/documentation baseline from PR
#46, notification backend v3 from PR #47, and the safe schedule cutover from PR
#48, production release evidence from PR #49, the hardened iOS notification
lifecycle from PR #50, and physical registration evidence through PR #55.
PR #56 fixed immediate Feed/Activity unread propagation, and PR #57 contains
the Feed/Map feedback fixes described below. The completed remediation release
candidate is version 0.5.3 build 6. Organizer and the 44 cached Xcode feedback
packages provide direct evidence that testers used 0.5.3 (5), superseding the
earlier claim that 0.5.3 (4) was the latest distributed candidate. The owner
explicitly authorized the 0.5.3 (6) release and reported that device QA was
already complete, waiving a redundant connected-iPhone rerun. The exact
`b498d92` candidate passed Simulator and Release archive gates, uploaded at
9:37 PM EDT on 2026-08-26, completed App Store Connect processing, and is now
`Testing` for Mugshot Team and Alpha Friends with the published note
`Welcome to Mugshot!`.

The Home Workbench and notification backend migrations are live through
`20260824171405`. Local, disposable-QA, live drift, and protected-data
fingerprint evidence closed on 2026-08-24.

Shared-profile compatibility repair (2026-09-28): current source accepts a
top cafe without map coordinates (focused native decoder test passed), and the
production v4 backend migration omits that optional summary entry for already
installed clients. KatMet's approved profile and published Mugshot exist; an
authenticated live read now returns the profile, one public Mugshot, and one
cafe in stats. The null-coordinate top cafe had caused native decoding to fail.
The data-less QA branch passed 66/66 hosted SQL contracts and was deleted;
production is at 183 migrations with protected content counts unchanged. The
native model change remains source-only until a separately authorized release.

## What works now

- Email/password, Apple, and Google authentication flows, session restore,
  profile completion, sign-out cleanup, and account deletion orchestration.
- Guest exploration and drafts, followed by account-scoped local adoption and
  signed-in Supabase authority.
- Guided Cafe, Home, and Elsewhere sip composition with durable drafts, pending
  submission recovery, photo handling, edit/delete, and visibility controls.
- Home Workbench recipe memory, brew templates, actual-versus-planned capture,
  coffee bag assets, reusable recipes, and owner journal projections.
- Remote Feed, Journal, profiles, likes, comments, mentions, reactions, tags,
  friend requests, blocking, reporting, moderation state, collaborative cafe
  lists, public share links, and privacy-aware projections.
- Current source presents the Option 1 People hub: incoming requests first,
  private contact invite/share/QR actions, horizontal explainable suggestions,
  then friends and sent requests. Contacts now chooses one phone recipient for a
  native Messages invitation; the number remains device-local and is not used for
  account matching. `people_v2` adds mutual, shared-context, and recent visible
  interaction signals with default-on missing preferences and explicit opt-outs.
  The client is implemented and passed Simulator visual QA. The additive
  `people_v2` migration is production-configured and verified with unchanged
  protected row counts. The exact source is installed and launched as
  `co.mugshot.app.dev` on Joe's connected iPhone; hands-on interaction and
  TestFlight acceptance remain separate.
- The shared owner/friend profile uses the approved Editorial Atlas layout: a
  compact 112-point photographic banner with a foam-white tappable
  Friends/Sips/Cafes dock, streamlined identity/actions, up to three compact
  owner-selected Favorite Spots, and Mugshots, cafes, exploration map, and
  tagged tabs. Sparse friend profiles collapse identity metadata and social
  links into a wrapping detail rail and do not render the former Taste overlap
  card. Favorite Spot creation presents all six reason categories at once and
  includes a visible custom descriptor path. The Cafes tab keeps one stable
  scroll owner around its lazy card grid. Friends Mugshots stay in Friends Feed and
  require versioned, explicit consent before appearing on public profiles in
  Sprint 1 source. Legacy default-on preferences do not count as consent;
  Private Mugshots never appear. This migration is not production deployed.
  Favorite Spots may originate
  in private history or Apple Maps only through an explicit owner publication
  of cafe identity plus a short descriptor; private media and notes do not
  cross that boundary. Owners can hide a tagged Mugshot from their profile or
  remove their tag. The map reuses the production MapKit surface and controls,
  omits the redundant profile-named ratings legend below the map, and the
  obsolete Profile Highlight is not rendered by the new UI.
- Owner Profile sharing now uses a dedicated profile share hub. It renders
  fixed Story and Post snapshots from the canonical link's recipient-visible
  projection when available, explicitly orders profile-published Mugshots
  newest-first, and resolves both HTTPS and durable private-Storage media before
  artwork generation. It packages the chosen image with `Add me on
  Mugshot — @handle` copy and the active canonical profile URL, and supplies a
  branded link preview to the native share sheet. The export model contains
  public profile fields and profile-published media only; Private Mugshots and
  journal-only content are absent.
- The remediation branch adds expressive Like/Love/Laugh/Yummy post reactions
  without replacing historical coffee-specific reactions, one-level comment
  threading, identifier-based tab behavior, compact Journal/Profile/Feed
  surfaces, recoverable photo deletion, and address-order-invariant local cafe
  reconciliation. Reselecting Feed returns to its top, while the scope control
  stays fixed during pull-to-refresh and the first 60 points of upward travel,
  then moves continuously beneath the clipped compact header over its measured
  height. At rest it uses the same eight-point gap above and below the scope
  rail; its zero-height refresh reader is outside stack layout and contributes
  no blank space. The control is rendered independently of lazy feed-card
  recycling so it cannot pop away at the handoff. Scope subtitles keep a stable compact
  layout footprint, preventing Your Mix from shifting the control when its
  matching sentence wraps to two lines. Structured comment mentions open their
  own profile/friendship destination even when that account is not tagged on
  the post.
- Journal keeps its tappable owner identity, hides the duplicate toolbar
  profile action behind a disabled feature flag, and presents a Mugsy upgrade
  holding screen for Taste Passport. Publish keeps direct edits for photos,
  identity, scores, and caption while Audience, Raw note, and Tag people remain
  compact inline controls; private-note editing remains in the reflection
  flow.
- Share output adds only allowlisted `@handle` and coarse city/state fields plus
  safer export bounds. Publish preview geometry and the share hub/sheet actions,
  formats, templates, controls, privacy flow, defaults, and collage behavior
  remain unchanged.
- Map, saved cafe state, discovery, cafe detail, reflection, widgets, share
  extension, universal links, and nearby cafe reminders. Cafe detail renders
  all remote Mugshots visible to the current viewer and uses local history only
  when no visible remote visit is available. Both historical HTTP URLs and
  current `mugshot-storage://` references resolve through the remote media
  pipeline. Same-name provider records with equivalent normalized street
  addresses are presented as one cafe; Map pins and detail queries combine
  their RLS-visible visits and media without mutating the source cafe rows.
- Feed keeps the Your Mix header to two lines with a compact first-card gap,
  and Map prevents its broad launch fallback from overwriting an
  already-authorized user's first current-location camera request.
- Reflection offers 12–18 relevant suggestions for every parsed drink
  preparation and Home brew method. The suggestion rail remains above the
  selected rows so adding a criterion does not move the available choices.
  Criterion importance is an account- and criterion-scope-bound local
  preference that survives future sips; criterion scores remain visit-specific
  and start blank.
- Central Add starts a fresh blank draft. Existing work is recovered only by
  choosing Resume draft in step one, selecting from the picker when several
  drafts exist, or opening a draft from Journal. The composer exposes a native X
  on every step and keeps Back beside it when an earlier step exists.
- In-app Activity with unread count, pagination, read actions, notification
  category preferences, and account-bound deep links.
- Caller-bound APNs registration and a durable Supabase delivery worker with
  production credentials and one Vault-backed minute schedule.
- Source build 5 notification lifecycle with typed sandbox/production
  environments, capability-gated v3 registration, shared local/remote
  authorization, account-bound foreground/tap refresh, authoritative badges,
  and privacy-safe notification analytics.

## Data authority

Supabase is authoritative for signed-in identity, public and social content,
visits, media references, cafe state, friends, safety, lists, Activity, device
registration, and Home library data. Account-scoped local stores remain
authoritative for guest data, unfinished drafts, pending submissions, cached
media, UI preferences, recovery commands, and offline presentation until a
remote write succeeds.

No local sample, cache, or fallback count may be presented as remote truth.

## Notification status

The notification backend is implemented and production-configured, but remote
delivery is not yet fully physically accepted. The Release/TestFlight app
carries the production APNs entitlement and the backend worker has both Apple
topics.
The Physical Debug sandbox entitlement and lifecycle hardening are implemented
on `main` through PR #50. A connected-iPhone build confirmed the Debug bundle,
entitlement file, and sandbox compilation condition, then stopped because the
installed development profile did not include `aps-environment`. Push
Notifications is now enabled for the Debug App ID. A replacement development
profile using the existing certificate and registered iPhone is active in the
Apple Developer portal and includes Push Notifications. The profile is now
downloaded and installed locally. Physical Debug uses that named profile only
for `iphoneos`; Simulator signing remains automatic. A signed device build
succeeded with `aps-environment=development`, and the app installed on Joe's
iPhone. The unlocked app launched, restored the signed-in session, presented
the just-in-time Activity education, received iOS authorization, and registered
one active sandbox installation with badge sync. Push opt-out removed that
sealed device row; restoring the preference recreated it, and a terminated
cold launch refreshed it while preserving the session. A normal cross-account
like then produced one sandbox delivery that the minute worker completed on
its first attempt. The signed iPhone showed the unread Activity item, opening
it set the authoritative unread count to zero, and the in-app destination
opened. The Feed bell remained stale until activation; a direct shared-store
observation fix on `codex/activity-unread-badge-sync` passed full-static 12/0/1
and a signed-device reproduction. A second normal like produced another
first-attempt sandbox send; opening it reduced the authoritative unread count
to zero and cleared both Activity and the Feed bell immediately without
relaunch. Foreground alert presentation,
visually observed background alert/app-icon badge behavior, terminated
notification taps, category suppression, sign-out, and production acceptance
remain.
Badge-aware v3 registration, final unread-count revalidation, worker payloads,
canonical scheduling, capability gating, and badge convergence are implemented.
In-app Activity remains available regardless of push state.

See [Notification system](NOTIFICATION_SYSTEM.md) for the precise contract and
remaining acceptance matrix.

## Current risks and gates

- Physical sandbox and production notification delivery still require the full
  signed-device matrix. Sandbox build/install/launch, permission, registration,
  preference-off/restore, terminated relaunch, one background APNs acceptance,
  unread Activity presentation, authoritative mark-one-read, and in-app routing
  passed. Immediate Activity/Feed unread propagation also passed after the
  direct-store fix. Foreground alert, alert/icon-badge observation,
  notification-tapped cold launch, category suppression, sign-out, and
  production remain.
- TestFlight 0.5.3 (6) is uploaded, processed, and `Testing` for Mugshot Team
  and Alpha Friends. The exact `b498d92` source passed Simulator and archive
  gates. The owner reported completed connected-iPhone QA and explicitly
  waived a redundant post-sync device rerun; Codex did not repeat that install.
- Migration `20260825030917_post_reactions.sql` is implemented and hermetically
  verified but is not production-configured. Expressive reactions cannot be
  described as live until the normal disposable-QA and production-release
  workflow completes.
- Migration `20260826143102_profile_editorial_atlas.sql` is implemented,
  hermetically verified, and production-configured. Favorite Spot saves, public
  tagged-profile hides, owner Friends-on-profile preferences, v4 profile
  projections, and v2 anonymous profile sip lists resolve in the connected
  Mugshot project. The client retains read-only legacy fallbacks for older
  environments.
- The 44 cached reports remain open pending replacement-TestFlight acceptance.
  Consolidated local and Simulator acceptance has passed. Physical-device
  testing is not a completion gate and will run only when the owner explicitly
  promotes a candidate; see the
  [feedback ledger](TESTFLIGHT_FEEDBACK_LEDGER.md).
- The Editorial Atlas profile has separately passed its hermetic v4 database
  contract check, eight focused Swift tests, deterministic Simulator interaction
  across all four tabs, and the final same-viewport design comparison. A signed
  `iphoneos` Debug package also builds and verifies locally. After owner
  promotion, the exact source installed and launched successfully as
  `co.mugshot.app.dev` on Joe's connected iPhone. The profile migration is
  production-configured. Physical profile interaction and TestFlight
  acceptance remain unclaimed.
- Local and remote state coexist intentionally; changes must preserve account
  isolation and zero-loss draft/publication behavior.

## Verification snapshot

`./scripts/verify-no-simulator.sh full-static` passed 11 checks with zero
failures for the documentation baseline. The notification backend branch later
passed full-static 13/0/0 on 2026-08-24, including local parsing of 184 SQL
files. A data-less disposable Supabase branch then replayed to repository head
and passed all 54 remote SQL contracts plus the canonical minute worker's
fail-closed invocation. Live release then aligned all 126 migrations, preserved
the counts and whole-row fingerprints of users, visits, Activity events,
notification preferences, Home data, and Storage objects, and recorded a
scheduled protocol-v3 200 response with zero claims. This proves production
configuration, not physical notification delivery or TestFlight acceptance.
The iOS lifecycle branch subsequently passed full-static 12/0/1 (optional
`pglast` skipped), 34 focused Simulator-hosted tests, and a Simulator
build/install/launch with Activity-surface inspection. The connected-iPhone
build reached provisioning and failed closed on its stale development profile;
the App ID capability is enabled and a replacement profile was generated on
2026-08-24. After local installation and an `iphoneos`-only named-profile
selection, the signed device build and app installation passed. The first
remote launch was denied only because the iPhone was locked. After unlocking,
the app launched and the physical sandbox authorization, badge-capable v3
registration, opt-out removal, restored registration, and cold-session restore
all passed. No synthetic Activity row was inserted. A normal second-account
like subsequently produced a first-attempt sandbox send and the expected
unread Activity item; mark-one-read and in-app routing passed. The stale Feed
bell issue described above was then fixed, compiled, installed, and physically
reproduced with a second first-attempt sandbox send.

The Feed/Map feedback change passed full-static 12/0/1 on 2026-08-24. Its two
focused camera-arbitration tests compile in the Simulator-hosted app test
bundle; runtime execution and a signed-device authorized-location launch remain
queued for the next consolidated acceptance pass.

The original revised 44-report remediation branch passed 425 unit tests, eight focused
UI journeys covering signed-in/guest shell behavior, Publish, photo removal,
profile routing, and detail privacy/layout, and visual review of all 43 cached
screenshots plus the text-only caption report. Full-static passed 12/0/1 with
only the optional local `pglast` parser skipped. The final signed Debug app
(`co.mugshot.app.dev`, version 0.5.3 build 5) built, verified its development
entitlements, and installed on Joe's iPhone. The initial automated launch was
denied while the device was locked; after the third QA source batch, the exact
current source built, installed, and launched successfully on the connected
iPhone. This completes only the physical build/install/launch gate, not manual
feature acceptance, production reaction configuration, report-level physical
acceptance, or TestFlight acceptance.

The 2026-08-25 Simulator-QA follow-up passed 17 focused composer/domain tests,
the Feed reselect and Taste Passport UI journeys, full-static 12/0/1, and a
normal Simulator build/install/launch with the restored signed-in Feed visible.
Manual Publish, criterion, close-control, and cafe-detail retesting remains in
the active walkthrough. These additions are not physically or TestFlight
accepted.

The second 2026-08-25 QA source batch passed 28 focused criteria,
Feed-motion, draft-domain, and cafe-media tests plus full-static 12/0/1; the
optional local `pglast` parser was the single skip. The third batch added the
shortened Feed hold and conservative multi-ID cafe stitching; five unique
focused Feed/cafe tests, offline verification 11/0/1, normal Simulator
build/install/launch, and connected-iPhone development build/install/launch
passed. Manual motion/composer/Tiny Nook acceptance remains, so no individual
feedback report or TestFlight state is promoted.

The initial Editorial Atlas profile source passed full-static 12/0/1, four
focused Swift tests, every deterministic Simulator tab, the final same-viewport
design comparison, and a signed `iphoneos` Debug package. The 2026-08-26
follow-up has additionally passed a focused PGlite contract covering default-on
Friends plus Everyone publication, opt-out restoration to Everyone-only,
strict Private exclusion, anonymous profile links, canonical cafe stitching,
private-history Favorite Spot publication without private media, tagged hides,
and sealed direct table access; five focused Swift tests; a normal app
build/launch; rendered profile inspection; and the reason-first Add Favorite
Spot Simulator journey. Migration `20260826143102` is live, its expected
tables/RPCs resolve, and the post-migration advisors introduced no error. The
intentional sealed-table/no-policy notices and caller-bound Security Definer
warning remain documented Supabase lint behavior. Physical interaction waits
for owner acceptance; the owner-promoted development build/install/launch on
Joe's connected iPhone passed. TestFlight acceptance remains pending.

The 2026-08-26 Feed/Profile-share QA follow-up passed a normal Debug
build/install/launch, 30 focused Profile/Feed-domain tests after correcting one
exact floating-point assertion, a green focused rerun, and live Simulator
inspection of both the compact Feed header and the regenerated Profile share
grid. The current share grid matches the live newest-first public Profile grid.
A read-only production query confirmed server ordering and identified durable
private-Storage references as the client-side omission cause; no remote rows,
objects, functions, or policies were changed. Full-static passed its 11
non-Xcode stages, skipped optional `pglast`, and reproduced the known Xcode 27
generic XCTest-framework Info.plist packaging failure; the normal Simulator app
build and focused tests passed. This source is included in processed TestFlight
build 0.5.3 (6). Distribution is verified; hands-on replacement-build
acceptance remains pending and no feedback reports have been closed from the
upload alone.
