---
document_type: living
status: current
last_verified: 2027-01-01
---

# Native Home and Recipes implementation

## Release state

The photo library is a development preview. Debug enables it by default.
Distribution keeps the existing [Home Sip V3](HOME_SIP_V3_AMENDMENT_2026-09-18.md)
setup and quick log. The baseline Home server contract was deployed through
`20260916020417_home_recipe_http_conflicts.sql`. The library and [mixed-version migrations](SUPABASE_RELEASE_WORKFLOW.md#home-recipe-activity-compatibility) are local candidates only.
An older device installation, an app launch or a Simulator pass does not
establish physical or TestFlight acceptance for this preview.

## Saved recipes and Home in Add

Development build 84 defers each Home phase to its own SwiftUI view. Build 83 nested the screens carrying the sip draft in a single conditional value. Five iPhone crash reports identified a main-thread stack overflow while constructing that value. The same entry path passed in the Simulator, so a regression test also checks the size of the selection independently of available stack space. Keep the phase identity, transition and draft bindings on the existing composer.

Saved still contains Imports, Recipes, Cafes and Lists. The Recipes row shows the most recently collected item and its private cover, including a newly saved syrup or foam. The library keeps a single optional Next up drink visible in Saved and in Add → Home. A newer save gets a short credited row above the plan. A separate list of recent photos omits both featured items. Removing a plan leaves the recipe in Saved and preserves the usual. Components stay available through the library, collections and ingredient search. They cannot become Next up.

Add keeps the native Log a Sip title, context choice and recovery controls. **Log a drink I made** opens Capture without a recipe. The usual opens a fresh Capture with prior preparation and a new rating, note and photo set. If there is no pin, a recent drink can be logged again. Next up starts preparation from the previous cup or current recipe. A specific suggested adjustment takes effect only through its labeled action. Long-standing brewing tools, method defaults, stored sessions, drafts, import review and conflict recovery remain reachable.

In development build 85, the visual drink editor shows shortcuts below the ingredients when a homemade recipe is linked. This works from **Use in a drink**, **From recipes**, and on reopening a draft or a drink. Editing the syrup or foam itself keeps the original controls.

**Oat latte** adds 6 oz of oat milk and 2 oz of espresso for one serving. Individual choices also include other milks, 3 g of matcha or 4 g of hojicha. The suggested amounts scale with servings. Once a milk or base is present, its shortcut disappears. A milk swap keeps the entered amount and unit. A base swap uses the measurement shown in the menu. The editor keeps ingredient IDs and step links, leaves the component version and its dose untouched, and saves the rows through the existing recipe and draft paths. It never saves a drink or logs a sip just because someone chose an ingredient.

Search accepts multiple words across names, creators, source sites, notes, tags, equipment and exact linked ingredients. All recipes switches between photos and rows. Filters cover ownership, source, favorites, untried drinks, components, hot and iced drinks, coffee and matcha, explicit short prep times, best ratings, recent attempts and a last decision of With a tweak. Results from friends open through the existing authorization check. Private collection membership and favorites live in the owner’s recipe workspace. A temporary **What can I make?** selection ranks direct matches and shows missing ingredients, possible substitutions and linked components. It omits ice and water. It has no stock ledger or automatic deductions.

Capture can connect or replace the recipe, remove the link while keeping the drink name, use a previous preparation, or open optional local adjustments and brewing details. Changing a recipe uses the same unfinished sip ID, keeps entered photos and reflection, and resets recipe-specific selections and visibility. Saved offers a recent Home draft for the active owner and rechecks the ID and scope when tapped. Hidden post editions do not appear among personal recipes or in the legacy archive. Existing source recognition and extraction remain separate from library navigation.

### Verification scope

The development preview passed 142 focused Swift tests in nine suites and
11 distinct Simulator journeys across targeted reruns. The journeys used
isolated guest data. They covered quick capture, an unrated private save,
resuming a private batch, audience changes, an adjusted cup and its original,
unfinished review, Next up, collections, nested ingredients, the usual and
a new drink built from a component. Closing the app on the private receipt
no longer offers that completed cup as a draft. A pending public submission
retains its independent recovery path. These checks do not establish live
provider coverage, production sync, signed-in friend access or owner acceptance.

RecipeDiscoveryTests covers newer saves with a plan, archived and component exclusions, exact linked versions, multiword search, tentative swaps and saved-only activity filters. RecipeLibraryUITests exercises private collections over a relaunch, Next up through Add, the usual and detachment, import review, inline recipe creation, historical versions and private save. LogASipV3CentralHomeUITests and NativeDesignAuditUITests now locate direct Home capture. Source parsing and diff checks are independent from actual build, Simulator, device and acceptance results.

A new drink or homemade ingredient needs only a name. An owner can add a photo, amounts, linked ingredients, directions and ingredient tags, or use the text builder. Unfinished edits remain drafts. A recipe edit creates a new version. Existing source and creator fields stay with the recipe.

### Recipe detail, making and private batches

- Detail opens the chosen recipe with a private cover picker, creator link when available, yield, explicit preparation time if supplied and the latest cup or batch. Recipe, Original, My usual, Last cup and Favorite cup appear when available. Repeat and a suggested change use recorded preparation. Neither replaces the original. Direct step selection opens that step.
- My cups shows dates, photos, scores, journal and next-time notes. Choose two cups to compare, favorite a result or repeat one from detail. Today’s changes can include amounts, a milk substitution, ingredients, serving multiplier and equipment. Prep details remembers settings by method only on request. No rating, media, feelings, batch selection or sharing permission is inherited.
- The guide can focus on one step or show all directions. Explicit ingredient tags take precedence. Otherwise a matching ingredient word narrows the list, with the whole list available in Ingredients. A structured wait or one clear duration gives a countdown. Otherwise the clock counts up. Timers follow dates through interruptions, without background alerts. The screen stays awake only for an active, visible guide. Protected friend originals use read-only steps and amounts, with no access to local ingredient links, edits or batch history.
- A saved component has Make this and Log batch. Optional amount made, photo and note stay in private recipe history. Pause restores the draft. Save batch produces a receipt without a Journal sip, rating or post. Pick an eligible drink from the receipt or choose an exact-version batch from a linked ingredient. A drink’s serving quantity stays independent of the batch yield. There are no stock deductions.

### Logging and recipe access

The **Capture → Sip → Review Mugshot** composer keeps the Cafe photo, criteria, weight, flavor, Mugsy, note and review controls. Home uses the sip score and a separate Make Again decision. A private sip can be unrated and photo-free. Returning to Private removes people tags and recipe approval. A note can have a smaller audience than a post. A private receipt can open the collage editor through its existing external sharing warning. Saving a drink as a recipe keeps the recorded measurements and excludes the journal.

Sharing directions requires a separate review. A signed-in owner can approve the visible steps, servings, credited source and plain ingredient rows on an eligible recipe. A friends post cannot include an Everyone recipe. Changing the audience or the cup invalidates the grant. The post worker uses the exact approved copy after the sip succeeds. Unverified access leaves instructions private. Imported external recipes and sources without reuse rights cannot be attached through this control.

A shared Home post can show an authorized recipe on its detail screen. Opening it checks access again. Saving a link preserves creator credit and still requires permission to open. Permission to adapt is separate. A protected original can be followed in a read-only guide. Its directions never enter a sip draft. The server must already support the existing workspace and recipe attachment contracts. No new server rollout is included.

### Private recipe and cafe covers

An eligible save from a single-subject post can keep one small, private cover on this iPhone. It remains available offline across launches while the item and its import receipt stay saved. A standalone homemade ingredient can have its own cover. Linked ingredients never inherit the drink photo. Personal choices and original library photos take priority.

Replacing or hiding the cover or removing the receipt removes the automatic thumbnail. It never enters Home sync, backups, posts, cafe listings or branded collages. Chosen recipe photos still use private Home media. Personal cafe covers and draft photos remain local. See the [social cover rules](SOCIAL_IMPORT_PILOT.md#private-recipe-and-cafe-covers) for eligibility and older saves.

This section supersedes the earlier preview navigation and sharing sequence. The dated reports below describe their respective builds.

## Social imports in the development preview — 2026-12-25

The [social pilot](SOCIAL_IMPORT_PILOT.md) supersedes the social-link and
multi-image behavior below in Debug. One Mugshot sheet can show several
cafes, drinks and homemade parts. The app reads supplied text, images and
short video files locally. A spoken “finish with” direction belongs in
the method even when the sentence ends in a component name. Only an
explicit amount and unit can produce a measured portion from that direction.
Media-derived amounts require review. A single link can carry a host thumbnail or a
system preview. Outside the video pilots, **Save when ready** requests
the system check on activation.
**Keep just the link** skips that check. Unreadable previews stay in
**Saved links** and can be checked again. A later share with readable
details can replace the bookmark without duplicating the original.

With the [on-device test](SOCIAL_IMPORT_PILOT.md#on-device-public-video-test)
enabled since build 45, a single public TikTok video or Instagram Reel can
open from Share with no Mac. A caption can show the drink or cafes while
the extension checks the movie. The sheet identifies frame-only and
caption-only results. A checked caption keeps creator credit and any linked
components. **Save when ready** hands the request to the active library.
If a transfer is interrupted, **Try again** or reopen Mugshot to retry once.
A refusal or second failure keeps the source in Saved. The original
recipe, confirmation, review and repeat protections still apply.

In [build 67](SOCIAL_IMPORT_PILOT.md#checking-visits-and-branches-in-build-67) the reader can use more of a high resolution
public frame for ingredient and direction text. A larger
image still needs the same checks for a missing quantity or
conflicting step. Supplied files keep their existing size.

In [build 66](SOCIAL_IMPORT_PILOT.md#reading-names-amounts-and-subtitles-in-build-66), a sequence of measured ingredients can end
with a spoken instruction without a pause or punctuation.
Keep the original numbers and units. A correction can require
review even when it omits a repeated unit. The review screen can flag a missing
transcript above the ingredients. A recipe recovered by backup dictation needs
review before it can enter the library.

In [build 65](SOCIAL_IMPORT_PILOT.md#checking-corrections-and-retries-in-build-65), a spoken measure and a written fraction can
describe the same dose. The reader normalizes them only for
comparison. If a measured addition appears in a direction
or across adjacent observations and the visible recipe does
not account for it, check the amounts before confirming.
When the creator withdraws an entire drink, a renamed draft
keeps the edit and needs another look. A second drink can
keep its own review state.

In [build 64](SOCIAL_IMPORT_PILOT.md#checking-directions-and-regions-in-build-64), an ordinary written caption with a standalone
recipe title and at least two distinct measured ingredients
can also start its method on the final list row. The reader
checks that the list still accounts for each measured portion
before treating a transition as an instruction. A timer belongs
to the step. An additional measured ingredient uses the same
conflict checks as a separate direction. Ambiguous alternatives,
unresolved amounts or multiple actions with a second dose can
still require a manual check. Recovering a step this way does
not authorize saving without review.

In [build 63](SOCIAL_IMPORT_PILOT.md#checking-shared-titles-signs-and-recipe-cards-in-build-63), the private reader can keep separate corrections
for more than one recipe on the same line. If more than one
preparation is plausible, check each one. Keep the original
measured amounts. A small diagonal and two offset digits in
the printed amount column can flag a fraction even when two
text readings agree on a whole number. The image check cannot
supply a replacement quantity. Close, tilted or faint type
can still lead to a wrong amount without a warning.

In [build 62](SOCIAL_IMPORT_PILOT.md#checking-the-evidence-for-each-recipe-and-place-in-build-62), a card in a photo collection can have one short
description and a stated yield between the title and the measured
list. Keep the yield with the preparation. A correction can name
a different drink. If it has no clear target, flag each plausible
match. A damaged ingredient row or an instruction split across
sources can require review even when the rest of the card looks
complete. A narrated title can introduce the serving even if
a caption only says when the creator drank it. Repeated text
on screen should not create a second drink. A separate garnish
can add to a measured amount of the same ingredient. Leave the
garnish unmeasured and check the original. If the post has audio
and neither speech nor subtitles could be read, check the draft
before saving. A video without an audio track needs no transcript.

In [build 61](SOCIAL_IMPORT_PILOT.md#checking-the-address-and-the-serving-in-build-61),
an invitation can supply the title for a sequence of measured
instructions. A competing title can keep the two sequences apart.
Compare counts of espresso shots separately from elapsed seconds.
Keep qualitative amounts as written. A bare unit appears as
**Unclear (tsp)** when the number is missing. A conflicting reading
of a printed fraction can leave that number blank. Never promote
an alternate reading to a replacement quantity. Explicit ingredient
withdrawals, uncertain serving sizes or instructions with no clear
preparation can require review. Check even a confirmed draft
against the source before making the drink.

In [build 60](SOCIAL_IMPORT_PILOT.md#reading-coffee-guides-and-recipe-cards-in-build-60),
match a detached quantity and unit only on a clear ingredient row.
An unreadable fraction can leave the ingredient in the review
without an amount. Keep the first written measure when the creator
supplies an equivalent. Compare compatible units for the same
serving. Check the method for missing ingredients and keep
disagreements out of quick confirmation. The reader cannot
determine the weight of an ingredient from its volume.

In [build 59](SOCIAL_IMPORT_PILOT.md#reading-alternate-descriptions-in-build-59),
a continuous set of directions can identify an extra measured
ingredient in a single serving. Require the same title and at least
one matching amount, or two independent matching ingredients with
their amounts. Every line must fit that serving. Keep the original
method and require private review. Preserve the earlier ingredient
list if someone starts editing, the read is interrupted or the
directions may describe a separate preparation. When two complete
versions disagree about a dose in a named recipe, keep the primary
version and ask for review. A separate cafe can remain available.

In [build 58](SOCIAL_IMPORT_PILOT.md#checking-visits-and-amounts-in-build-58),
keep more units with the ingredient in French, Italian, Portuguese
and Spanish, including drops and spoonfuls. Preserve an ambiguous number
as written and ask for review. Keep each numbered instruction with
its own line when checking alternate measurements. A conflicting
quantity, an extra dose in a direction or an unlinked method for a
homemade ingredient can stop quick confirmation. Verify that the dose
belongs in the drink before adding a row. Avoid changing an open edit.

In [build 57](SOCIAL_IMPORT_PILOT.md#reconciling-a-caption-and-its-media-in-build-57),
check a drink with a written method against a continuous list
under the same name. Verify a shared measure and the role of any
additional ingredient. An extra row requires review. Preserve
qualified units, such as a level spoonful, and leave estimates
as text. An introductory card and an adjacent measured serving
can describe the drink separately from the batch that follows.
Do not borrow a batch amount or method to finish a serving.
Keep a spoken ingredient without an amount even when one subtitle
contains both measured and unmeasured additions. If a creator changes
an amount, keep the original and show the disagreement for review.
If someone has begun editing, keep the open recipe intact.

In [build 56](SOCIAL_IMPORT_PILOT.md#keeping-a-preparation-with-its-drink-in-build-56),
an ingredient in a compact list can have an unstated amount, a
range or a kitchen measure such as a pinch. Preserve the text of
a range. Never choose the low end to fill an amount. A missing
required dose in a drink or its preparation can block a quick
confirmation. Check and edit the card to confirm it yourself.
The dedicated photo sequence still allows explicit confirmation
of its listed omissions. Automatic saving has separate requirements.

Keep instructions to let a mixture stand, cool or rest with the
correct batch. Compare a preparation with any explicit pour in
another card. A marker that landed in the ingredient list can
represent the title of a batch. Move it only with enough evidence to
account for the rest of the list and a single matching dose. Ask for
review when the title, link, method or amount is uncertain. Keep the
measurements from a full batch separate from the serving size.

In [build 55](SOCIAL_IMPORT_PILOT.md#checking-the-whole-reading-in-build-55),
check a creator's correction against the written amounts. When the
ingredient and two readings are clear, show both amounts for review.
Keep the original draft intact. Do not infer a missing unit, or
apply a number to a different ingredient solely because its amount
matches. If several ingredients could be affected, ask the person to
check the quantities.

A drink can itself be a preparation in another drink. An instruction
can also contain another measured list that belongs to a serving.
Hold related cards for review if the boundary is unclear. Independent
cards keep their own decisions. A capitalization change alone does
not turn an otherwise identical preparation into another saved copy.

In [build 54](SOCIAL_IMPORT_PILOT.md#reviewing-incomplete-posts-in-build-54),
an independently measured caption with instructions can stay available
for review when the first image is unreadable. Keep the gap between
slides. Never connect an amount on one side of a missing image to an
ingredient on the other. If the post advertises subtitles that Mugshot
cannot read, check the original before accepting the recipe.

An amount just before a drink heading can describe one serving from
the batch above it. Keep the batch ingredients and method separate.
A reference such as “add the syrup” does not supply a quantity. If
Mugshot cannot link the two confidently, check both before saving.

An untouched preparation preview can become a single drink with that
preparation linked. Require an exact copy of the preparation, including
its yield, ingredients and instructions, plus a measured serving.
Carry warnings forward and require review. Preserve any edits and
avoid replacing a card once its editor has opened. If that card must
stay visible, leave the duplicate preparation off on the new drink.
When a photo shows ingredient names and amounts in separate columns,
repeated aligned rows can supply pairs. A fraction with a possible
missing space needs a check against the original image.

In [build 53](SOCIAL_IMPORT_PILOT.md#reading-cards-and-addresses-in-build-53),
compare the drink, any homemade preparations and their instructions
before saving. A titled card can put the ingredient above its amount.
When Mugshot joins those lines, check the pairings. Separate cards can
describe a drink and a cafe, or two different recipes. A photo description
can also identify a conflict with an otherwise complete written recipe.
Conflicting measures and names need review. If a preparation is linked,
its own batch measures stay separate from the amount used in the drink.
The name, a measured amount and an explicit reference can connect
instructions to a preparation in another part of the same scene.
Check the result before saving. If the video fails, a named list with
two or more distinct measured ingredients can stay in review without
inventing a method.

In [build 52](SOCIAL_IMPORT_PILOT.md#separating-recipes-in-build-52),
check each proposed title against its measurements and steps. A
creator can show a drink and describe only how to make its syrup.
Repeating the written amounts while naming the drink should not
create a second card. A separately measured drink can still appear.

In [build 51](SOCIAL_IMPORT_PILOT.md#reading-the-whole-post-in-build-51),
the same post can yield a drink and cafe suggestions. The reader can
join an amount on a recipe card to its ingredient, use available
subtitles and speech, and keep separate batches with their drink.
Look for progress while Mugshot checks the rest of the post. Choose
**Save when ready** to leave and continue in Mugshot. A later step or
batch can add detail to a matching recipe. A change to a measurement,
an incomplete read or a possible different use needs review. Personal
edits take precedence. Confirmed drinks and components use the same
private library and repeat protections as other imports.

In [build 50](SOCIAL_IMPORT_PILOT.md#city-tags-and-cafe-filters-in-build-50),
a tagged city can help Mugshot match a shop named in the post or the
first seconds of a video. Review the name and street, then confirm
the cafe. To find it later, open Saved → Cafes → Want to Try and tap
**Filters**. Choose the city or **Imported** when available. The button
shows how many cafes match. All Cafes and Favorites each keep their
own choices. These filters leave the recipe library unchanged.

In [build 49](SOCIAL_IMPORT_PILOT.md#instagram-locations-and-share-feedback-in-build-49),
share a public Instagram Reel to Mugshot. If Instagram supplies a cafe
tag, the name can appear before the movie finishes, even without speech.
**City tagged on Instagram** means the creator named the business in
the caption. Check the Maps address or open the card to change it.
A name without enough address information requires a location choice.
Mugsy switches props as the work changes. A tap accompanies the first
result. A success pulse follows confirmation. **Ready for Mugshot**
means the private request will finish when the app opens.

Build 48 checks [public TikTok cafe tags](SOCIAL_IMPORT_PILOT.md#tagged-cafe-review-in-build-48).
The post's name appears above the Apple Maps listing. Check the address
and choose **Confirm & save to Want to Try**, or open the card to search
or skip it. **Save when ready** leaves an unconfirmed tag in **To review**.
Re-share the link to check an untouched older review made only of
narration, or use **Check again** in Saved. A named recipe, confirmed
choice or completed save keeps its existing review or receipt.

Build 47 also supports [public TikTok photo posts](SOCIAL_IMPORT_PILOT.md#tiktok-recipe-recovery-in-build-47).
**Checking photo** shows progress through the set. Expand a recipe to
review ingredients and steps, then choose which drinks and components
to keep. A homemade preparation can stay linked to its drink while the
original drink keeps its own dose. Instructions can span adjacent slides.
For a narrated syrup, a title and spoken directions must agree.
Missing amounts are left open. Reconstructed recipes always require
confirmation, including after **Save when ready**. For an earlier bookmark,
use **Saved → Shared posts → Saved links → Check post → Check again**.
Return to **To review** for the results. A repeat keeps earlier selections.

In build 46, a city-only cafe roundup that finds just one named branch
can check other addresses near that result. A single matching name can
show **Matches the sign**. The person still chooses a branch. Opening an
older unresolved cafe can also show alternatives without replaying the
post. Previously selected locations stay intact.

For a separate test, a developer can [pair a Mac](SOCIAL_IMPORT_PILOT.md#paired-mac-test)
for specific authorized posts or, from build 43, public Reels and TikTok
videos the tester actively shares. An existing bookmark alone cannot start
a public video check. The sheet shows useful caption results while the Mac
checks the video. A checked video without a cafe or recipe offers a private
bookmark. A failed transfer offers a retry. **Save when ready** continues
that check on activation. Confirming a measured recipe in the sheet lets
Mugshot add a verified finishing step before filing an unchanged recipe.
Conflicting quantities go to review. A confirmed drink and its included
parts appear together. A standalone syrup goes to Components. Confirming in
Saved can remove the source rows while presenting a receipt, so recipe,
component and cafe edits resolve the current row by ID. An expired pairing
returns the user to the ordinary preview and bookmark flow.

From development build 44, a single measured recipe can be read from a
long line of ingredients and numbered steps. The reader keeps optional
toppings and measures such as a pinch or splash. Screen prompts and
unmeasured subtitles alone cannot supply the ingredients.

If an earlier import mistook those prompts for ingredients, open the
drink in **Saved → Recipes** or the pending review in **Shared posts**.
**Review corrected recipe** appears only for an eligible original drink
with no measured ingredients and an identifiable prompt, while the same
owner still has the matching checked reply. Review the measurements in
the editor and choose **Save** to add a new version. Cancel leaves the
original intact. An unsaved review still needs **Confirm & save**. The
correction does not start a new read.

For repeat shares, Mugshot checks the current owner's saved request before
reading images again. A verified preview can provide a creator handle and a
clean post address. A handle alone never creates a library item. A roundup
shows names while Maps checks the addresses. Tap a row to choose a branch
or search, and use its checkmark to change the selection. More options holds
the manual alternatives. The private action stays at the bottom.

When a sender supplies a collapsed recipe or a list with steps between
ingredients, a single complete, measured recipe can show **Confirm & save**.
The action includes the selected homemade components. **Keep for review**
is also available in More options on a new share. A conflicting amount,
missing method, partial read or preview cannot take this shortcut. A standalone
syrup belongs in Components. Ordinary repeat shares keep the same creator
credit and original link if a bookmark gains details.
An existing receipt can identify the drink and linked homemade parts when
sharing the same URL again. A partially saved roundup reopens the remaining
locations with the prior saves available to expand.

**Save when ready** applies to one post and the current owner. On activation
Mugshot files clear results in Want to Try and Recipes. Uncertain items go
to **Saved → To review**. The app preserves original servings, optional
variations and equipment, and can reuse one batch across drinks from the
same post. Existing favorites, user notes and personal versions stay intact.
No login to a social app, inventory change or public action is involved.
The separate OpenAI pilot is off. It can process a permitted attached
movie after opt-in and a server eligibility check. It cannot fetch a post.

## Recipe library and Home preview — 2026-12-21

> Earlier behavior. For the current development preview, see [Saved recipes and Home](HOME_RECIPES_IMPLEMENTATION.md#saved-recipes-and-home-in-add).

This section supersedes earlier descriptions of the default screen, recipe
intake and the save and share sequence **when the preview is enabled**.
The dated reviews below describe their own candidates. The existing workspace
continues to own saved recipes, immutable versions, attempts and brew sessions.

### From a shared post to one saved drink

1. Choose Mugshot in the iOS share sheet. A clear cafe share follows the place
   flow. A recipe with usable text opens one editable review. An ambiguous
   share offers **Save a recipe** and **Save a cafe**. The person can switch
   from a recipe to the cafe picker.
2. Text, a pasted caption and a chosen screenshot feed the same reader.
   Apple Vision reads the image on the device. Check the highlighted warning
   against the original text. The reader preserves a range, a splash or a
   missing unit without converting it into an invented quantity. Additional
   details fill gaps without undoing an edited or removed row.
3. For a supported website, Mugshot reads Recipe JSON-LD, then marked
   ingredient and instruction fields, then readable recipe text. It asks
   which drink to save for distinct results.
   A short or restricted social link alone cannot establish a recipe. Keep
   it for later, paste a caption or add a screenshot. The website reader
   cannot transcribe a linked video or download its cover.
4. **Ingredients & steps** opens the drink. The amount of syrup in one latte
   belongs to the latte. A syrup batch has its own ingredients, yield and
   instructions. Recognized homemade components start selected together.
   Deselecting one leaves its serving on the drink. A mention alone creates
   no batch. A person can choose an existing component in the in-app review.
5. **Save to Recipes** in the extension secures the selection in a protected
   local inbox. **Ready for Mugshot** is a handoff receipt. When Mugshot is
   active it writes the whole drink, selected components and receipt together.
   It removes the pending item only after a successful write. No second save
   is required. **Keep for later** preserves unfinished captions in **To review**.
   Reopen the draft to preview the text or remove it with confirmation. Cancel
   creates no new entry.

The app writes each selection once. Replaying the same request returns the
same drink. A repeated recognized source can open the earlier recipe or add
missing components while keeping personal changes and the original cover.
Two creators can use the same drink name. Website recipe names distinguish drinks on the same page.
Short and expanded social URLs can remain distinct if the source does not
provide a common post identifier.

### Finding it again

**Saved → Recipes**, **Journal → Recipes** and **Home → All recipes** show
one owner’s collection. The first drink gets a wide image and linked component
cards. For several drinks, the newest save appears first in a two-column grid.
A new sip changes the label to **Made today** and keeps the original position
and cover. One column and stacked controls accommodate larger text.

The photo button selects a private replacement with a confirmation and a
restore action. Missing or unreadable art shows Mugsy. A photo added to a sip
belongs to that Journal entry. It never silently replaces the recipe photo.

**Ingredients** follows exact linked versions. Cinnamon can find pumpkin syrup
and a latte labeled **Via pumpkin syrup**. Each result appears once. Opening
a component shows its method and drinks that use it. **Use in a drink** starts
the visual builder with that component selected. A new drink can start from
photos, a base, ingredient search or **Write it down**. **Add to this cup**
uses a combination once. **Save as a new recipe** keeps it for reuse.

### The daily path

- **Add → Home** leads with a search and name field. A name alone is enough
  for a private sip. Make again offers the last completed drink and one pin.
  A duplicate or missing pin leaves room for the next distinct recent drink.
- A repeat opens today’s setup. The cup uses a change made today, then a
  recipe exception, then the usual coffee and equipment for that method.
  A remembered coffee can outlast the bag. There are no balances, stock
  deductions, restock messages or setup prerequisites.
- On the drink, **Make this** starts at instruction one. Start a timer only
  on request. A component detour returns to the same instruction. **I made it**
  skips the instructions. A recipe with no steps offers no invented guidance.
- **Capture → Sip → Review Mugshot** uses the shared composer. Home omits
  place reflection. Score, flavors, criteria, a Journal note and **Would you
  make it again?** are optional for a private save. **With a tweak** can add
  a private reminder. Going back within this sip keeps its photo and reflection.
  Starting another sip resets the audience, tags, photo, notes and scores.
- Changing 20 ml to 15 ml affects this cup. Only choosing to keep the amount
  and then saving the sip creates **My usual**. **See original** still shows
  20 ml on the same tile. Retrying a failed preference update uses the
  existing sip and checks its version before applying anything.
- **Private** ends with **Save to Journal**. Friends and Everyone require a
  score, caption and a personal photo or explicit Mugsy choice. Tagging leaves
  the audience choice unchanged. Friends posts stay out of Everyone Feed
  and can appear on eligible public profiles under existing profile settings.
  The note starts private and can only match or narrow the post audience.
  Returning to Private drops tags. A reminder, source image, recipe and
  linked batches stay out of the new post. Existing protected post drafts
  follow their original recovery path.

### Storage and rollout boundaries

The Debug share extension uses `Info-RecipePreview.plist` to accept up to
ten images and one short movie alongside text and a web URL. Distribution
retains its existing text and link activation. The app group has
separate development and distribution inboxes. Only the
active owner can submit or acknowledge an entry. Guest adoption copies and
checks the original recipe inbox before removal. Pending social work stays
in its original guest space. Social records strip raw captions.
The private recipe retains its source credit and link where supplied.
The owner export includes pending reviews, local workspace records and
referenced private photos. Account deletion removes the local account data.

Library metadata is optional on the existing schema-version-1 document.
Covers use private image files outside the document. The new writer preserves
the existing owner, revision, replay, size and immutable-version checks. A
legacy update keeps library metadata and surviving captions by sip ID.
New library writes carry `supportsRecipeActivity` on the private collection,
even if this is the first selected sip photo or ingredient batch. A second
candidate migration protects new fields omitted by older app versions.
Both compatibility migrations are required before distribution. A
missing library writer leaves the local change pending. An interrupted image
download can be retried without uploading a missing local file. See the
[server rollout](SUPABASE_RELEASE_WORKFLOW.md) and
[data flow](REAL_DATA_FLOW_STATUS.md).

`MugshotRoadmap.recipeLibrary.v1` restores the prior route when false.
`MugshotRoadmap.recipeShare.v1` can pause new extension submissions separately.
The library requires the existing `MugshotRoadmap.homeRecipes.v1` feature.
`MugshotRoadmap.homeSipV3Route.v1` still controls the central composer.
Switches preserve pending imports, versions, sip drafts and local media.
An in-progress library cup can finish during rollback.

### Verification and launch gates

Use `RecipeCollectionTests`, `HomeRecipeWorkspaceTests`,
`RecipeLibraryUITests`, `LogASipV3CentralHomeUITests` and
`HomeRecipesJourneyUITests` for the core journeys. The disposable
[database contract](../supabase/tests/home_recipe_library_compatibility.sql)
exercises owner denial, duplicate saves, stale writes and legacy preservation.

#### Local evidence — 2026-12-21

The iPhone 17 Pro Simulator ran iOS 27.0 and the Debug app using the
repository version 0.5.3 (8). A local source app supplied one synthetic
example per case through the iOS share sheet. The seven handoffs passed.
These measurements run from the share sheet screenshot to the first
Mugshot screen screenshot. They include automated taps and test waits.
They cannot predict speed or recognition rates for live social apps.

| Supplied example | Observed result | Elapsed |
| --- | --- | --- |
| TikTok-format URL and caption, app closed | One preview. One confirmation queued the latte, syrup and foam. Opening Mugshot showed all three. | 4.7 s |
| Caption alone | Editable preview | 4.7 s |
| Chosen screenshot | Editable preview with serving rows and a review warning | 5.6 s |
| Chosen screenshot and URL | Editable preview with source | 5.7 s |
| TikTok-format URL alone | Choice of recipe or cafe. Keeping the recipe and returning to Mugshot showed To review. | 4.7 s |
| Instagram-format URL alone | Choice of recipe or cafe. Cancel ended the review. | 4.0 s |
| Apple Maps URL | Existing Find a cafe screen | 4.8 s |

The Simulator journeys also covered a first save, a larger library, name-only
logging, returning from a component, personal amounts after relaunch, a private
save after audience changes, and the previous Home route. A separate sample
collection contained 313 records. The first drink and grid also opened on an
iPhone SE (3rd generation) Simulator running iOS 18.6. Automated accessibility
checks included hit regions, clipping and descriptions, with separate
large-text checks for recipe navigation and the friend picker.

The device build used a local build number override for 0.5.3 (30).
Signatures, version numbers and development profiles passed for the app
and all three extensions. This is build evidence only.

#### Before distribution

Verify the migration on an isolated hosted
backend and check the older and newer clients together. Exercise permitted
TikTok, Instagram and website examples on a signed iPhone. Record input
types, app versions, time to a correct preview and missing or incorrect facts.
Test a cold launch, resume, offline recovery, restricted sources and real
VoiceOver navigation. Inspect a post as owner, friend and outsider with
disposable accounts. Confirm the private sip survives an interrupted post
and a retry creates at most one published sip. Do not log personal source
content. TestFlight remains a separate owner-authorized release step.

## Local interface review — 2026-12-12

The [native review](audits/native-redesign-2026-12-12/README.md) covers a
separate source candidate. Central Home keeps setup first. The quick path
can still save without a rating. The Journal library uses adaptive filters
and an editor with Save in the navigation bar. A transient make reads the
current in-memory entry by ID. The existing workspace still owns saved
attempts, edits, resumable sessions and conflict resolution. A recipe or
make that fails to save keeps its current values and shows the error below
the navigation bar. Tapping a measurement label focuses its number field.
Edit preparation returns to the entered measurements before another save.
Quick log and guided capture use the whole disclosure row for optional
details. Opening and closing it preserves the drink name. More bag details
retains the roaster. The bag and equipment sheets can still be cancelled
without saving.

After a private save, Share opens a separate post for review. A new
post starts with Friends. Resuming an existing draft preserves that
draft’s choice. Review shows the selected source in full. A recipe
created with the post can have a narrower audience than its sip.
Choosing a purchased source removes Everyone as an option for
the instructions. The existing permission switch still
governs public reuse. The attachment sheet distinguishes current access
from access after publishing and identifies the specific version. It
explains that linked versions have their own permissions and that
others can retain copies after an audience change. Both phone sizes
showed the complete action on the first screen at the default text size.
The check uses local instructions and stops before publication.

The original version chosen in Full details has its own approval.
Choosing Private for the post’s recipe does not restrict that version.
Approving Everyone can widen access to it. Approving Friends leaves a
public version public. Changing the sip audience clears the approval
and returns Full details to Name only. The existing submission can
still contain an approval when a recovery view lacks the version picker.
The action repeats that approval. At accessibility sizes, Review puts
the audience summary above the action so the form stays scrollable.
The first-post notice repeats the permission. Back preserves the
draft and its approval. See the
[service trace and limits](audits/native-redesign-2026-12-12/README.md#two-recipe-audiences).

Journal’s recent private makes open My make in the existing Home stack.
This entry point selects by saved ID and leaves resolution to the active
workspace. Missing entries show Make unavailable. New and resumable makes
keep their separate setup and recovery paths. Back returns to Home and
Done returns to Journal.

The private entry displays recorded measurements and the separate post
status. Compare makes reads actuals for both Preparation and older Coffee
entries. The attachment sheet identifies the version, current audience and
audience after publication. The restriction on linked instructions and the
existing eligibility check still apply. Simulator fixtures do not establish
hosted sync, device reminders, photo recovery or publication acceptance.

## 2026-09-18 V3 architecture

- `LogASipV3ProductionView` remains the visible coordinator for Cafe, Home, and
  Elsewhere. `HomeRecipeExperienceView` remains the Journal library/history
  destination and is no longer the default central Home handoff.
- A Home coordinator state in the durable Sip draft owns guided/quick path,
  setup, current phase, preparation session, private attempt, and the stable
  publication-draft link. The numbered path is Setup 1/4, Capture 2/4,
  Reflection 3/4, Saved 4/4; adaptive Make is unnumbered.
- `HomeBrewMethod` is an additive string-backed method registry with safe unknown
  decoding, preserved aliases, custom method names, method families, default
  values, criteria suggestions, and original Canvas-drawn vector identities.
- `HomeRecipeTemplate.preparation` serves coffee, matcha, hojicha, tea,
  components, complete drinks, and custom work. Legacy `.coffee` records remain
  readable and are not rewritten.
- Home attempts preserve frozen targets, independently optional actuals,
  custom-field values, manual/displayed score evidence, criteria, importance,
  sensory selections, private note, make-again intent, and next-time note.
- A private attempt and its media are account-scoped and durable before Saved or
  Review is shown. Async save work is fenced to the originating account.
- Sharing adapts that saved attempt into the standard production Review Mugshot
  flow with a stable publication draft. General brew details exclude recipe
  instructions; only an explicit exact-version Full details attachment can
  expose them after rights/audience confirmation.
- `MugshotRoadmap.homeSipV3Route.v1` is independent from the existing Home
  Recipes flag. An explicit stored false restores the previous central route
  without deleting V3 recipes, attempts, sessions, drafts, or media.

## 2026-09-17 repair architecture

- `HomeRecipeExperienceView` is the Home coordinator. It accepts explicit
  initial recipe, preparation, and attempt identities plus an explicit host exit
  callback. The generic Sip composer becomes an adapter only after a private
  Home attempt enters sharing.
- Attempt drafts support keep/discard behavior. Discard removes the selected
  unfinished make, its unfinished sessions, reminders, and only media that no
  remaining record references. Empty template and attempt envelopes are hidden
  or removed rather than presented as resumable work.
- Preparation sessions decode older records conservatively and add optional
  `phase` and `preparationCompletedAt` fields. Preparing, awaiting reflection,
  and saved are distinct; optional fields preserve wire compatibility with
  existing account workspaces.
- Attempts add optional publication status alongside the existing publication
  draft identifier. Publication state is private workspace metadata and does not
  widen the public post projection.
- Frequent editor changes are debounced while navigation/save boundaries flush
  synchronously. Image decoding and resizing move off the main actor. The
  account-scoped atomic workspace remains the durable source of truth.
- Missing referenced media is an explicit retryable synchronization/share error.
  Remote conflict recovery can refetch the canonical workspace when the first
  conflict fetch fails instead of trapping the account behind an unusable action.
- These additions live in the existing workspace JSON payload and require no
  Supabase migration. Production remains aligned through
  `20260916020417_home_recipe_http_conflicts.sql`.

## Product behavior

### Home and daily logging

- Journal > Home retains independent My makes and Recipes collection state,
  surfaces active batches and interrupted drafts first, and provides usuals,
  recent makes, Earlier entries, intentional empty states, and the full library.
- Central Add > Log a Sip > Home opens setup-first inside the existing composer.
  A visible quick-log shortcut needs only Capture and Reflection. Neither route
  requires a recipe, rating, photo, measurement, or guided preparation, and
  selecting a recipe never forces guidance.
- Saving always opens the real private attempt. Make again, Save as recipe, Share,
  favorite-result, batch-serving, history, comparison, and next-time-note actions
  operate on that saved attempt rather than a transient example.
- Repeating retains the selected recipe version and targets while clearing old
  actuals, photos, ratings, and reflections. A historical variation can be chosen
  explicitly. Unchanged makes create no recipe version; Update my recipe appends
  an immutable version and Just this time remains the default.

### One flexible recipe system

- Preparation, Component, Complete drink, and Blank are starting templates,
  not separate data models. Only the name is required.
- New-recipe creation is template-first and progressively discloses inspiration,
  beans/equipment, ingredients, instructions, yield/tags/notes, and custom fields.
  Source-only and arbitrary custom recipes remain valid.
- Search covers names, tags, methods, beans, and equipment. All, Coffee,
  Components, Drinks, and user-tag filters coexist with pinned and recent recipes.
- Built-in and custom fields can be renamed, reordered, hidden, and restored per
  recipe. Stable metric identifiers preserve calculations independently of labels.
- Inspiration links store Instagram, TikTok, or website URLs and creator credit;
  unavailable links never block saving and no video extraction is promised.

### Preparation breadth

- Espresso starts at 18 g, 1:2, and 28 seconds. Ratio or yield can drive the
  calculated counterpart. Grind, temperature, preinfusion, pressure, and notes
  remain optional. Targets never become recorded actuals.
- Pour-over starts at 20 g and 300 g with three editable steps: bloom to 60 g and
  wait 40 seconds, pour to 180 g, then finish to 300 g at 1:20. Incremental and
  cumulative water modes can be mixed; guidance exposes the current cumulative
  target, next action, timer, and previous/next navigation.
- Cold brew separates brew ratio, steep duration, and serving dilution. A batch
  uses durable timestamps and optional reminders, resumes after relaunch, and can
  produce multiple serving logs without duplicating batch production.
- AeroPress, French press, immersion, moka pot, batch, siphon, Turkish/ibrik,
  Vietnamese phin, pods, flash brew, percolator, boiled coffee, instant, matcha,
  hojicha, western/gongfu/cold/iced tea, chai, milk/foam, syrup/sauce, tonic,
  blended/frozen, complete drinks, and unknown methods receive sensible editable
  starting fields. Quantities scale by multiplier,
  servings, or coffee dose without silently changing time, temperature, grind,
  pressure, or steep duration, and without mass/volume conversion.
- Components and drinks use ingredient checklists and ordered instructions. An
  ingredient may point to an exact immutable recipe version and amount. Its detail
  opens without losing parent edits. Preparation readiness is explicit and making
  a parent drink never creates a child attempt unless the user separately logs one.

### Discovery and sharing

- Existing Feed, Saved, and shared-recipe entry points open the unified recipe
  detail. An accessible recipe can be saved as a reference, made directly, or
  adapted into an editable personal copy with retained attribution and rights.
- Protected no-copy instructions are authorized for viewing/making without being
  persisted into an offline attempt or adaptation. Archived versions remain
  resolvable by historical attempts.
- A private attempt is saved before Review Mugshot opens. Review uses the
  attempt's real media, supports Friends or Everyone, previews the post payload,
  and preserves its draft on failure.
- Recipe attachments are explicit, version-specific, audience-checked, retry-safe,
  and non-recursive. A parent never publishes linked component instructions.
  Private notes, next-time notes, inventory, and private media paths are excluded.
  Component-only and photo-free posts are supported. Unrated private results
  remain complete but must satisfy the standard score requirement before posting.

## Architecture and data ownership

`HomeRecipeWorkspaceStore` owns an atomic account-scoped document under
`Application Support/MugshotHomeRecipes/<account scope>/workspace-v1.json`.
Recipes, immutable versions, attempts, frozen target snapshots, optional actuals,
preparation sessions, batch references, drafts, preferences, and conflict state
have typed identifiers. Account and operation fences prevent an old asynchronous
task from applying after an account change. Guest adoption is verified and
idempotent.

Private attempt images use generated basenames in the existing owner-only
`home-coffee-bag-photos` bucket under
`<owner>/home-attempts/<generated basename>`. Durable receipts make uploads
idempotent and allow authenticated downloads on another device. Owner export v4
includes the workspace and private media; optional posting uses the separate
publication media path only after Share.

`home_recipe_workspaces` is owner-readable and RPC-write-only. The RPC binds the
expected owner, compares revisions, mirrors recipe identities and immutable
versions, and stores full private content in `private.home_recipe_contents`.
Shared projections use explicit nested allowlists and retain source attribution.
Linked-reference ownership and cycles are validated atomically. Conflicting edits
preserve both drafts and displaced immutable versions for explicit reconciliation.

The additive migrations do not fabricate journal visits, reinterpret ambiguous
legacy values, or remove legacy `.recipe` reading paths. Existing structured
legacy drafts remain in their lossless composer until a safe adapter exists.

## Verification record

### 2026-09-18 Home Sip V3 evidence

- The generic Debug app, unit-test target, and UI-test target build for the iOS
  Simulator SDK. The focused Home workspace suite then passed 30 of 30 tests on
  a clean iPhone 17 Pro Simulator running iOS 27.0.
- Added focused coverage for the data-preserving V3 route flag, expanded method
  catalog, custom method/field identity, additive round trips, and unknown actuals.
- Added central-entry UI coverage that asserts Home opens setup-first inside the
  composer rather than the retired **What did you make?** route. That journey
  passed on iOS 27.0.
- The two-surface Quick Log journey passed Capture 1 of 2, shared Reflection 2
  of 2, and an unrated, photo-free private save on iOS 27.0. Direct Setup and
  Quick Log rendering was also inspected on that runtime.
- Xcode 26.2's XCTest keyboard bridge stalled while driving iOS 27 text input.
  The UI test uses a DEBUG-only deterministic launch value to exercise the
  production save journey without altering release behavior. This is recorded
  as a test-tooling limitation, not an application fallback to iOS 26.3.
- The repository full-static gate passed 13 required checks with zero failures,
  including generic app/test/UI compilation, cached Deno tests, and the complete
  hermetic Home authorization, conflict, privacy, and retry contract set.

### 2026-09-17 repair evidence

- `scripts/verify-no-simulator.sh full-static` passed all 12 required checks
  with zero failures. The optional local `pglast` parser was unavailable and
  skipped; repository migration timestamp validation still passed.
- The generic Debug app, app-unit target, and UI-test target compiled without
  booting or launching Simulator. The 28 focused Home workspace tests include
  new fixtures for calculation switching, method defaults, preparation phases,
  protected-source readiness, draft/media discard, and publication linkage.
- Cached Deno tests and every hermetic PostgreSQL behavior/security contract
  passed, including Home owner isolation, immutable versions, CAS conflicts,
  linked privacy/cycles, source rights, projection policy, and protected Storage.
- Documentation validation and diff integrity passed. No migration or remote
  deployment was required or performed.
- Per the owner’s no-Simulator instruction, executable iOS tests and connected
  journeys were compiled but not run. Navigation dismissal, camera/system UI,
  background timer recovery, Dynamic Type, VoiceOver, and publication retry
  remain queued for the consolidated runtime gate; no physical or TestFlight
  acceptance is claimed.

### Earlier implementation evidence

Tier 4 acceptance used synthetic local data and a disposable, data-free Supabase
branch containing all 177 repository migrations through
`20260916020417_home_recipe_http_conflicts.sql`. Production was targeted only
after that acceptance and a fresh restorable physical backup.

- All 65 files in `supabase/tests` passed together. The seven formerly stale
  provider-queue/moderation expectations now follow the current local-text and
  reactive-human-moderation contract.
- `qa/pglite/check-home-recipes.mjs` and the remote-screening hermetic contract
  pass owner isolation, conflicts, cycles, projection allowlists, attribution,
  audience consent, retry idempotency, and non-recursive privacy.
- Hosted native acceptance on iOS 26.3 passed real Auth sign-in, workspace sync,
  typed projection decoding, private JPEG upload/download into a second store,
  immediate conflict recovery, account isolation, and unrated photo-free
  publication. The same run passed all 21 `HomeRecipeWorkspaceTests`.
- Simulator journeys pass independent creation and unrated logging for espresso,
  pour-over, cold brew, component, complete drink, and blank recipes; guided
  mixed-water pour-over; a cold-brew batch resumed after relaunch; exact-version
  linked component preparation without a child attempt; and private saving.
- The final consolidated iOS 26.3 bundle passed all 21 focused Home tests and all
  three end-to-end journeys together with zero failures.
- The linked component/drink journey also passes at
  `accessibility-extra-extra-extra-large`. Preparation water rows expose explicit
  accessibility labels, values, and stable identifiers.
- The repository full-static gate passes 12 required checks with zero failures;
  optional `pglast` parsing is skipped when that package is unavailable.
- Production dry-run named only the two reviewed Home migrations. Deployment
  advanced live history from 175 to 177 migrations. Auth-user, visit, recipe
  identity/version, and Storage-object counts; whole-row fingerprints for visits
  and recipe records; and every bucket visibility value matched before and after.
  The new tables began empty with RLS enabled, anonymous RPC execution denied,
  authenticated RPC execution granted, and business conflicts mapped to HTTP 409.
- The default-on/explicit-off rollback behavior and all focused Home tests pass
  together (22 tests). The signed Debug candidate built, installed, launched, and
  remained running on Joe's iPhone 16 Pro without changing the App Store marketing
  version or build number.

The acceptance branch `home-recipes-acceptance`
(`rfjbunvhidcyyzyzcyvh`) contained only synthetic `.invalid` users and disabled
schedules. It was deleted after the final hosted runs, stopping its hourly charge.

## Earlier Home Sip V3 rollout gates

These gates describe the earlier route. Use the [current preview gates](#verification-and-launch-gates) for the photo library.

Home Sip V3 is present in source and defaults on behind its independent,
data-preserving route flag. The remaining gates are:

1. Complete the remaining broad iOS 27 journeys for guided preparation, relaunch,
   account switching, media, publication retry, Dynamic Type, VoiceOver, and
   Reduce Motion. Focused workspace, central setup, and quick private-save
   acceptance already pass on iOS 27.0.
2. Promote the same candidate to a connected iPhone only after the owner requests
   hardware acceptance. The current task does not claim physical acceptance.
3. Treat any later TestFlight archive/upload as a new explicit release gate with
   its own build number, candidate evidence, and What to Test handoff.
