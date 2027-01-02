---
document_type: living
status: current
last_verified: 2027-01-01
---

# Saving a cafe or recipe from a social post

## Private recipe and cafe covers

For a completed save of one cafe or recipe, the development app can keep one small cover from the original post. It checks the active account, import receipt and original post or exact Maps branch. A standalone syrup or foam needs its own single-subject save. A drink’s linked ingredients never inherit its cover. Link-only, incomplete, excluded and ambiguous saves stay out.

Mugshot ranks available stills and sampled frames on device. Faces, dense text, packaging, poor quality and weak subject matches can leave a cover empty. Original library photos and personal choices take priority. When no usable local cover exists, opening an eligible save can check the original post through Link Presentation. This includes saves already authorized for previews in development build 82. Earlier saves without that permission require a manual check. In **Cover photo**, tap **Check for a post cover**, select the thumbnail and tap **Done**. Cancel leaves the previous choice intact. There is no bulk lookup, extra paid service or change to recipe extraction.

A selected thumbnail stays in protected, account-specific storage on this iPhone while the item and its import receipt remain saved. Replacing or hiding it or removing the receipt removes the automatic thumbnail. It is excluded from backup, sync, public cafe images, posts and collages. Other candidate images stay temporary. The [data flow](REAL_DATA_FLOW_STATUS.md#private-recipe-and-cafe-covers) distinguishes this thumbnail from temporary analysis evidence.

Verify with a one-recipe save, a single cafe with a confirmed branch, a multi-stop post, a linked syrup, a standalone syrup, an inaccessible preview, and a switch of accounts. Relaunch offline to check the automatic cover. Replace it, hide it and remove the import in separate checks. Verify the owner’s own photo stays intact. A successful reader test alone does not verify a live preview.

**Development only. The access pilot is open.** The owner reported link-only
results from TikTok and Instagram on build 33. No native payload was
measured in that exercise. The later [iPhone checks](#iphone-share-checks)
on development build 36 measured three real shares. Each supplied a link
alone. The owner first confirmed permission for those three posts and
later extended this private test to public Instagram Reels and TikTok
posts they choose to share. The [on-device test](#on-device-public-video-test)
and [paired Mac test](#paired-mac-test) are separate from the controlled
matrix. This scope does not establish
rights for other users or a public rollout.

A shared link, an offered preview and
readable media are three different things. Simulator results describe only
Mugshot's behavior for the specified inputs. Do not use them for platform
coverage, accuracy, latency or vendor selection.

## Confirm in the share sheet

Development build 77 supports new and repeated shares of supported public
TikToks and Instagram posts. A repeat can reopen the same owner's pending
review. A confirmed choice or saved receipt stays intact.

1. Share the post to Mugshot. Mugsy shows findings as they arrive. **Done**
   leaves a private request. **Undo import** removes the current request
   only while it still belongs to this sheet. An already dispatched check
   can still cost money.
2. Mugsy checks Apple Maps automatically. If the original name misses,
   it can try the coffee business name without a generic ending. Check
   the listing and full address. **Save to Want to Try** records that
   choice and closes the sheet. If multiple branches match, tap the
   correct address. **Change branch** lets you revise a choice. Mugsy
   checks the postal town on a numbered tag and combines duplicate
   evidence for one listing. There is no manual search in this flow.
   If no address is verified, keep the post privately for review.
3. A single recipe opens with amounts and steps expanded. Review any
   warning, edit as needed, then tap **Save to Recipes**. A standalone
   syrup goes to Components. A drink and its required homemade parts
   travel together. Additional uncertain results stay in review.
4. Recipes and grouped saves show **Ready for Mugshot**. The owning app
   files those exact picks on activation without asking again. A dismissible
   **Saved privately** notice lists the names and destinations of new
   local receipts. Cloud synchronization can still be pending.
5. On a slow read, use **Check again** when offered, or dismiss and share
   the same post again. A pending enhanced check reuses its existing job.
   A repeat cannot undo the original import. The app can also resume work
   on activation. Device-only mode needs no server pass.
   The enhanced path depends on [sheet access](SUPABASE_RELEASE_WORKFLOW.md#share-sheet-access).

On build 71 the owner reported success with one cafe and one recipe. The
cafe still required a manual search in Saved.

## Private imports in build 71

This section governs the direct iPhone pilot. The older instructions for
**Save when ready** still describe other paths and earlier builds.

- With `MUGSHOT_ON_DEVICE_POSTS` enabled, share one supported public TikTok
  video, photo post or Instagram Reel to Mugshot under an active owner.
  Once the private request is on disk, leave with **Done** or stay for
  discoveries. **Undo** can remove only the new, unchanged request.
  A repeated share reopens the existing result. A saved link and a
  completed library write have separate receipts.
- The native reader uses available creator text, tagged locations, cover
  and slide details, timed subtitles, OCR and on-device speech. It samples
  across supported public movies up to ten minutes, including opening and
  closing material. It can miss brief overlays, unavailable speech and
  media withheld by the platform. A public link guarantees no access to
  comments, pinned corrections, location tags or the underlying movie.
- In **Saved → Import**, check **Processing**, **To review**,
  **Recently saved** and **Saved links**. Empty sections stay hidden.
  Open a completed cafe or recipe from its receipt. Select **How Mugshot
  found this** for the observed sources. The private cafe list retains
  All cafes, Favorites, Want to Try and its filtered Map view.
- The app can file uniquely supported cafes and complete recipes.
  Disputed measurements, model-only suggestions and required parts
  stay together for review. A source-wide warning can hold the whole
  group. A newer personal edit or delivery receipt takes precedence.
- In a build with `MUGSHOT_SOCIAL_READ_PILOT`, signed-in owners can
  choose **Enhanced imports** once or continue **On this iPhone**.
  A successful server grant is required before a new public read can
  stage anything. Guests stay on device. The [server pilot](SUPABASE_RELEASE_WORKFLOW.md#private-social-import-pilot)
  is active for one account. After opt-in, OpenAI can receive selected
  text and up to four redrawn images. These can include personal details.
  The source URL, original movie and audio stay out of the model request.
- Direct media checks use the existing ephemeral reader so the app can
  validate each redirect, byte limit and source identity. Ending the
  sheet can interrupt those checks. The app resumes work on activation
  and authorizes eligible evidence uploads through an Apple background
  session. Once queued, the worker can finish independently. Reopen
  Mugshot to reconcile the result. A budget or service failure preserves
  native findings. An unreadable source remains a private link.
- A public-post packet allows 24 observations, 8,192 text bytes and four
  JPEGs of up to 768 pixels and 192 KiB each. Excerpts can come from
  late in the movie. The attached-movie option below remains separate.
  A withdrawn recommendation or ownership mismatch blocks disclosure.
  The app rejects expired packets after 24 hours and removes them on
  the next writable scan. Server evidence clears on dispatch, cancellation
  or expiry. Turning off enhanced reads blocks new local sends immediately.
  An offline device must reconnect to notify the server.

### Testing enhanced imports

On December 31 the signed development build 72 replaced build 71 in place
on the paired iPhone. All 53 compared files matched before launch. After
the share function went live, the app requested a pass on relaunch and
the server issued it. The grant check involves no OpenAI call.

The owner then shared a public TikTok and saw a named cafe in about
five seconds. The extension submitted evidence, polled and acknowledged
the result. The job matched the post and settled at 588 microdollars.
Apple Maps returned no listing for the longer business name. A manual
shorter query found the shop, but the original error stayed visible.
This verifies in-sheet model delivery on one TikTok. It leaves branch
accuracy, the new save interaction and direct Reel delivery open.

For build 74, a separate Simulator check used the reported venue and
town with an example frame reference and the public caption's location
hashtag. The real Apple Maps service returned no match on the first
query. The second query found one cafe at the same street address the
owner had selected. Together the two lookups took 0.92 seconds in that
run. The app offered the listing for a tap and left it out of automatic
saves. This check did not reread the video or call OpenAI.

The owner saw two entries for one storefront on build 76. The public
TikTok tag named a different municipality from its printed address.
The old combined query returned no results. A build 77 Simulator check
opened that short link with the native reader and sent only the shop
name and postal town to live Apple Maps. One listing matched the expected
numbered street and region. The isolated inbox accepted one **Save to
Want to Try** on a repeat share. The model proposal was simulated. This
check did not process video or spend OpenAI credits.

For a live check, use a new public TikTok and a new public Instagram Reel.
Keep the sheet open. Match the request to a new job and a settled charge,
then confirm the displayed address or recipe in the sheet. Reopen Mugshot
and verify one private receipt and the correct library destination. A
previous receipt or on-device finding alone cannot verify model delivery.

Earlier on December 31 the signed development build 71 opened after an
in-place update from build 69. All 51 files compared before first launch
matched. The separate production app stayed at build 8. Saved → Import
showed **Enhanced imports** after the one-time choice. The server recorded
that choice under the approved account.

Share a new public post. Previously saved posts can reuse earlier receipts.
If the sheet closes early, open Mugshot to finish. Review the result in
Saved → Import and check **How Mugshot found this** against the original.
To return to device-only processing, expand **Enhanced imports** and tap
**Switch to this iPhone only**. The approved account can keep checking
new posts until the $10 monthly budget runs out or the owner turns off
enhanced imports. There is no post count or end date for that account.
The server reserves one cent per check and returns unused funds when
usage is known. If less than one cent is available, the iPhone keeps
reading on its own. Each UTC calendar month starts a fresh budget.

### Release measurements

Keep a sealed, authorized set outside source control. Score 50 cafe and
50 recipe cases per platform plus 20 mixed and 20 negative posts. Record
unavailable and partial sources separately. Run the same cases through
native, enhanced and Mac reference readers. Use a separate observation
file per reader. Use the same case numbers. The
[scorecard](../qa/social-share/score_matrix.py) accepts counts and timings
only. Run it with `--help` for the JSONL contract. No URLs, screenshots,
captions, handles or source media belong in that report.

Test 12 real shares per platform plus six repeats on an unplugged iPhone.
Exercise immediate dismissal, Undo, offline recovery, termination, account
changes, old receipts, spending limits and persistence. Measure p95 durable
receipt within 1 second, p95 repeat within 500 ms and median first finding
within 5 seconds. Require at least 95% cafe identification, 99% automatic
branch accuracy, 98% exact amounts and units and 90% complete recipes on
readable material. Include end-to-end results for all attempts. Require
zero unsupported saves, duplicate writes, duplicate charges or owner leaks.
Synthetic samples test the scorer only. The blinded and physical gates
remain outstanding.

## What works in the development app

1. From the iOS share sheet choose Mugshot. Alternatively use **Saved → Import**
   or **Recipes → + → Import a post**. A known guest or signed-in account must
   already be active. TikTok and Instagram post links are recognized locally.
   An existing draft or receipt for the same owner and verified post can
   reopen before image recognition. A link by itself stays eligible for an
   upgrade. A thumbnail supplied by the host stays in memory in the share sheet.
   For a share missing readable details outside the video tests, ask the host for a thumbnail within
   1.2 seconds. A thumbnail never counts as a full movie. **Keep just the
   link** stores a bookmark without requesting a network preview. A later
   share with a useful caption can replace it. A verified short-link
   destination keeps its owner and creator association through the upgrade.
   After a completed write, sharing the same link again can show the names
   from the private receipt. Expand **already saved** on a partial import
   to see which cafes or recipes are done. Older receipts without names
   still show a count.
2. The sheet separates cafes from drinks. Distinct addresses need a matching
   city and local clue before a single exact coffee venue is preselected.
   The names appear together. Up to three lookups run concurrently in the
   sheet. Expand a row to compare branches or skip it. A checkmark
   controls inclusion for a resolved address. An exact restaurant name can
   be offered for review. Filter unrelated businesses even in the right city.
   When a city-only lookup finds no plausible name, a single retry may add
   Coffee to that query. A business tag within a clearly named coffee
   roundup can suggest a name, never a confirmed address.
   Map lookup sends place clues to Apple. It does not send the post link.
   A recommendation stays with its cafe and apart from the personal note.
3. Check amounts, adjust instructions and include or skip the homemade parts.
   A single measured recipe reconstructed from a supplied caption keeps
   **Confirm & save** at the bottom. A new share can instead use **More
   options → Keep for review**. Missing methods, differing amounts, partial
   reads, mixed results and system previews require the fuller review.
   One confirmation covers the checked results. A shared syrup links to one
   exact recipe version, with a separate dose on each drink. The sheet’s
   preview is temporary. After a completed save, the app can keep a
   [private cover](#private-recipe-and-cafe-covers). Otherwise the recipe
   uses Mugshot artwork.
4. Outside the direct queue, **Save when ready** records an explicit choice for this one post during
   a slow map search, for an attached movie or for a single post link.
   The extension closes after the request is on disk. Work resumes in the
   owning app on activation.
   The direct iPhone route resumes on activation. The separate paired
   Mac test can finish a requested read between launches.
   Only the owning app writes the final library items. Clear private
   results can be filed then. A partial read, disputed amount or uncertain
   branch stays under **Saved → To review**. A reviewed parent and its parts
   enter Recipes together. A cafe enters Want to Try. The sheet's **Ready for
   Mugshot** confirms the handoff. A completed item has a library receipt.
5. Outside the video tests, a link check asks [Apple Link Presentation](https://developer.apple.com/documentation/linkpresentation/lpmetadataprovider)
   for a preview, which can contact TikTok or Instagram. Only the original
   post or a same-platform expansion of a supported short link qualifies.
   An Instagram creator prefix must resolve to the same kind and exact
   shortcode. The singular and plural Reel paths can identify the same
   Reel. Other media kinds and changes in case remain distinct.
   The checked address and creator handle can distinguish
   bookmarks and identify a repeat. A handle never supplies a place name.
   Repeated foreground events for the same account no longer restart an
   in-flight check. The app allows ten seconds for TikTok and twenty seconds
   for Instagram. The app can read a labelled title, a supplied image or a representative
   local clip. It ignores remote player URLs. A preview suggestion requires
   review. If the preview fails or lacks details, keep the original in
   **Saved links**. **Check post** allows a retry. Neither a failed lookup
   nor an empty link creates a cafe, drink or completed receipt.
6. Reopen the original from Shared posts, the saved recipe or a cafe with
   a link. Check pending items, retry a connection or remove a draft. Once
   the cafe sync is acknowledged, removing a completed history item drops
   its local post association and tips. Saved recipes retain their credit.
   No automatic list addition, favorite, visit, sip, inventory, tag or post.

The normal Maps, supported website and single screenshot paths remain
available. The shared list cache carries edit permission and no verified
audience. Use the existing explicit list action from the cafe. A future
private-list option needs a current audience and an owner and role check at
the same write boundary. A shared list must never receive the source or tip.

## Access decision by source

| Source | Authorized matrix coverage | Permitted path established here | Decision |
| --- | --- | --- | --- |
| TikTok | 0 of 12 | Examine a post that a tester is allowed to supply. [Query Videos](https://developers.tiktok.com/docs/en/tiktok-api-v2-video-query) checks ownership against the authorized TikTok account. [Embed](https://developers.tiktok.com/doc/embed-videos/) is a display feature. | Paired testing of individual public videos only. Measure short links, slides and missing captions separately. |
| Instagram | 0 of 12 | Test authorized direct shares. [Instagram oEmbed](https://developers.facebook.com/documentation/instagram-platform/oembed) limits the returned content and derivatives to embedding. [Instagram terms](https://srt.facebook.com/help/instagram/581066165581870) address permission for automated collection. | Keep oEmbed out of extraction. Measure Reels, carousels and single images separately. |
| Supplied originals | Separate controls only | A tester supplies a file they have permission to process. [Apple SpeechAnalyzer](https://developer.apple.com/videos/play/wwdc2025/277/) is used only with an installed English model on a supported device. | Test screen text and speech separately. A file cannot prove a link-only route. |

### iPhone share checks

On December 22 the owner supplied two TikTok short links and an Instagram
Reel. Each original address opened the expected post in its native app on
the paired iPhone running iOS 27.0.1. Selecting Mugshot from the iOS share
sheet ran the time-limited diagnostic in signed development 0.5.3 (36).

| Sender | Shares | Recognized links | Titles or text beyond the link | Images / movies / audio offered |
| --- | ---: | ---: | ---: | ---: |
| TikTok 48.2.0 | 2 | 2 short links | 0 | 0 / 0 / 0 |
| Instagram 459.1.0 | 1 | 1 link | 0 | 0 / 0 / 0 |

Three distinct records came back from the iPhone. None flagged an incomplete
read or multiple links. The check ends before analysis or library writes.
No captions were added. The check was turned off and its on-device report
cleared. These unclassified observations are outside the 24-case authorized
matrix. They measure what the extension received in these three handoffs.

Separate iPhone checks requested previews of the original URLs, including
subresources, with no supplied cookies. Each API matched all three expected
destinations and creators and offered a title and image. Neither exposed
video or a remote player URL. The older
[LPMetadataProvider](https://developer.apple.com/documentation/linkpresentation/lpmetadataprovider)
returned in 1.04–1.81 seconds and the Swift
[LinkMetadata](https://developer.apple.com/documentation/linkpresentation/linkmetadata)
check in 0.85–1.19 seconds. These single samples include possible cache
effects. They measure preview availability only.

An isolated hardware test separately passed two generated local movies
through the build 36 attachment, frame, speech and parsing code. It used
no caption, social URL, account or external model. A silent clip yielded
two fictional cafe candidates in 2.33 seconds. A narrated clip yielded a
drink draft and English speech in 3.74 seconds. Neither test verified a
venue or wrote a receipt. The Simulator lacked the English speech model
and marked the narrated read partial, retaining the frame evidence.

The phone transcribed a finishing instruction correctly, but the original
parser put the sentence in the ingredient list. The corrected parser
recognizes “finish with” as an instruction, including unpunctuated lines
ending in syrup or foam. Replaying the same evidence locally retained
three measured ingredients and the directions. Amounts from media still
require review.

### What the earlier link checks established

On December 22 the two short links supplied by the owner returned a creator
title and representative image through Link Presentation on macOS. Neither
offered a movie or remote video URL. A test app shared the same pair as
URLs through the iOS Simulator share sheet. Both checks finished with no
usable cafes or recipes. Both original links survived relaunch, with no
completed receipts. The first run exposed a stale **Reading** status when
a row changed sections. A regression test reproduced it on build 34 and
passed on build 35. These checks are separate from the native share matrix.
Neither post was sent to OpenAI.

The next development check repeated the two links on a fresh Simulator
and added a separate public Instagram Reel. The sending app passed only
the URL through the iOS share sheet. Standalone iOS Link Presentation
checks returned an image for each, with no movie provider or player URL.
The TikTok previews identified the creators. The first Reel checks failed
during app activation. A trace showed cancellation and a ten-second
timeout. After preserving the active request and extending the Instagram
budget, a valid preview arrived in 17.14 seconds. It identified the
creator and supplied no recipe. The full share tests produced
three retained links, zero cafes and zero recipes. Results from looking at
the public posts in a browser are separate from these measurements.

A second Instagram test reproduced a redirect from a plural Reel URL to
the creator's singular Reel URL. The preview arrived in 4.52 seconds in a
standalone iOS check. After the matching fix, a new check through the share
sheet added the creator credit. Across two TikTok and two Instagram URLs,
the Simulator retained four distinct bookmarks, four bylines, no playable
movies, no extracted recipes and no completed cafe saves. The Simulator
sender exercised a different path from the native app checks above.

### Private caption check on iOS Simulator

An isolated share sender passed the same two TikTok URLs and second
Instagram URL with their corresponding visible captions. These posts
were already available in a public browser session. The sender supplied
the unedited text explicitly, outside the app target. The extension
received the text through the iOS share sheet. No automatic page reader
or external analysis was involved. These examples and receipts remain
outside source control. Coverage of fresh links remains unknown.

| Input | Local result after opening Mugshot |
| --- | --- |
| Coffee roundup | Four names and tips. Two manually confirmed Apple Maps venues saved to Want to Try. Two names without a specified branch stayed open for review. |
| Drink caption | One drink with eight ingredients, five steps, two alternatives and one tool. The quarter-teaspoon serving points to the exact version of a four-ingredient mix yielding about 15 drinks. |
| Standalone component | One syrup with six ingredients, one simmering instruction and the optional ingredient preserved. |

The three records in the recipe library each had one version and kept the
originating post and author. Repeating the three links alone reopened
the corresponding local results, including the outstanding locations.
The private tester's choices do not affect a real account. Nothing was
sent to a paid model. No production worker or distribution was enabled.

In one recording of this controlled run, the first details appeared
about 1–2 seconds after the sheet started opening and about 4–5 seconds
after the automated share target tap. The captions were supplied and
the links already had bookmarks. These estimates include display and
test harness delays. They do not measure finding or reading a new video.

A separate Mac check started with four known names and cities. The bounded
Maps lookup returned its first suggestions in 371 ms and all four groups
in 608 ms in one run. Two names had multiple branches. An exact restaurant
match required confirmation. These timings exclude acquiring and reading
the post. Do not use them as an end-to-end latency claim.

### On-device public video test

Development 0.5.3 (45) adds a separate, explicitly enabled iPhone route.
Build the Debug scheme with `MUGSHOT_POST_READER=MUGSHOT_ON_DEVICE_POSTS`
for the app and share extension. Check the active library once in Mugshot.
The tester can close the app and disconnect the development Mac. No pairing,
post registration, server, manual caption, media upload or additional
subscription is required. The build setting is unset by default and has no
effect in Release. The owner's authorization covers this private test.
Distribution requires separate confirmation of permitted scope.

1. Share one eligible public TikTok video, TikTok photo post or Instagram
   Reel to Mugshot. The extension first looks for that owner's receipt. Where the
   share supplies only a supported link, **Private · On this iPhone** indicates
   the phone is checking it. The phone contacts the source site and its media
   host. Ordinary network and cellular data use applies.
2. A useful recipe or list of places can appear while Mugshot checks the
   video. The editor and address choices stay usable. The phone uses
   AVFoundation, Vision and installed local speech recognition.
   **Video checked** requires a decoded movie. **Video frames checked** means
   no speech or subtitle text was available for the audio. **From the
   caption** and **Post details · Video unavailable** identify usable
   evidence without a decoded movie. A partial result still
   needs review. A branch sign can help select a location but never selects it.
   For a TikTok photo post, **Checking photo** shows progress. **Photos
   checked** means the supported set was decoded. A skipped image or
   truncated set makes the result partial.
3. Confirm a measured recipe to include the selected batches, or choose
   the right branches to add to Want to Try. A confirmation during the
   initial read fixes the measurements. Mugshot can add a matching spoken
   finishing instruction on activation. A conflict returns to review.
   The extension hands off the private request. The owning app files it.
4. **Save when ready** allows an immediate return to the feed. Reopen
   Mugshot to resume that specific check. A transient connection failure
   while fetching the post keeps the pending link through one more app
   activation. **Try again** can use that retry sooner. A second failure,
   a refused response or an expired check leaves a private link in Saved.
   **Check post → Check again** starts a new check. **Keep just the link**
   never queues a check. A link never counts as a saved drink or place.

The reader works with the public structured data returned to a signed-out
iPhone. A TikTok short address can expand once to a video or photo post. An Instagram
share address can expand once to a Reel. Validate the actual post and its
creator before using a media address. A login wall, private or deleted
post, region restriction, unexpected redirect, site change or absent
public data can prevent a read. Supported page bodies are at most 3 MiB.
A public movie is limited to 48 MiB and ten minutes in build 51. The
phone reads up to 192 frames with a maximum side of 1,080 pixels. Local
file imports retain their two-minute limit. A TikTok album can supply up
to ten pictures of 4 MiB each. A subtitle file can be up to 64 KiB.
Sampling can miss small or brief text. Speech transcription depends
on device support and installed assets for the language. The reader
tries English when the post supplies no usable language hint.
The direct route uses no paid model, remote transcript service or Mac fallback.
See the [data flow](REAL_DATA_FLOW_STATUS.md) for cleanup and disclosure.

In a disposable, unpaired iOS Simulator library, a URL-only share host sent
two authorized TikToks and a Reel through the real extension. All three
returned creator credit and decoded frames with zero Mac requests. A
four-cafe roundup retained two chosen addresses and left two to review.
A drink with eight ingredients and five steps kept its linked homemade
mix. A six-ingredient syrup appeared under Components. The results survived
relaunch and a repeat reopened the receipt. The Simulator lacked English
speech. A separate native macOS reader test using the same post logic
recovered the syrup's additional spoken step. These are three specific
examples. They do not count toward the controlled iPhone share matrix.

The final Simulator pass covered 12 system and library checks. Confirming
early kept the written method, and the serving card opened the four-spice
batch with a link back to the drink. All 262 focused tests in 17 suites
passed with the direct reader enabled. The ordinary Debug configuration
passed 73 tests in six affected suites with the reader off.

Build 45 replaced development build 44 on the owner's iPhone. All 54
checked development files matched before first launch. The development
process was verified and the separate production app remained on build 8.
The first automated device test stopped at Apple UI automation authentication
before exercising the reader. Do not count that launch as a physical share.

With the Mac reader stopped and no pairing, a disposable iPhone app ran
the 15 matching reader sources against the three original URLs. The local
English speech model was available. Each read returned creator credit and
decoded video. Reopening each result returned its original ticket. The
temporary movies and disposable inbox were cleared. These are single
observations from requesting the post to the first useful result and to
the completed read. They exclude opening the sheet and saving the result.

| Public post | First result | Full check | Evidence on the iPhone |
| --- | ---: | ---: | --- |
| TikTok cafe roundup | 1.751 s | 8.434 s | Four cafes and one sign read from a frame |
| TikTok iced latte | 2.395 s | 10.032 s | Eight ingredients, five steps and one linked spice mix |
| Instagram syrup | 0.909 s | 7.336 s | Six ingredients and two steps, including the finishing instruction from speech |

A separate iPhone test passed each URL through the iOS share sheet from
a local sender to the installed development extension. It reopened the
four-cafe review and recognized the saved drink, mix and syrup. No existing
items were overwritten.

To check fresh reads under iOS extension limits, a temporary copy used
an isolated guest inbox and a URL-only test adapter. The other 23 Swift
files were identical. All three shares reached **Video checked** in that
extension. The cafe sign appeared at four seconds and showed a different
branch from the one suggested by Maps. No address was selected. A single
confirmation queued the latte and mix together. The syrup went from one
step to two before confirmation. Those handoffs used disposable storage.
These checks do not establish exactly what each platform app supplies in
a new share. They are separate from the controlled native-app matrix.

Before enabling the route for other people, verify the scope for platform
access, automated analysis, temporary media copies and retained private
thumbnails, including [Apple
App Review sections 5.2.2 and 5.2.3](https://developer.apple.com/app-store/review/guidelines/#intellectual-property).
Keep the distribution gate closed until the controlled checks and privacy
review are complete.

### Checking visits and branches in build 67

**What changed.** A location tag can identify one stop in a
longer guide. During tour detection, earlier images no longer
consume the first 40 slots and hide all the timed text and
speech that follows. The reader still uses the existing limit
on evidence per post and checks whether each stop is supported.

The location search validates and deduplicates the returned
rows before it displays at most 12. Two eligible branches still
count as a tie even if one would have been below that cutoff.
A reply with over 64 rows is unavailable. When a completed
search provides no applicable local result, an eligible name
can get a more specific coffee search. A provider failure does
not trigger that extra search.

For qualifying high resolution public videos the text reader
can use an upright 810 by 1440 frame or its landscape equivalent.
The pixel ceiling is unchanged. Smaller frames, uncertain
geometry and attachments keep their prior treatment. In a
separate synthetic H.264 movie on the Mac, 22 of 24 recipe
cards had all their numbered rows in order before the change
and 24 did afterward, allowing differences in unit spacing.
This measures one fixture. The larger frame can cost time
and memory. It does not establish iPhone performance.

**Verification.** Four new tests failed before the changes.
A broader run then found two cases where an earlier address
with the same provider ID hid the matching branch. The reader
now checks the tag before dropping duplicate IDs. The corrected
build passed 747 tests across eight iOS Simulator suites.

In 64 controlled reads the same two visits appeared with and
without unrelated frames on the speech and timed text paths.
All 16 positive cases kept both locations. The 48 controls
kept the actual visit and excluded the other mention. These
inputs used fictional listings. Signing and configuration were
checked locally for development build 67.
The share sheet walkthrough below covers builds 66 and 65.
The new build has no direct social app or owner acceptance.
Distribution remains on hold.

### Reading names, amounts and subtitles in build 66

**Try a post that changes its mind.** Compare the creator’s
original instructions and the correction with the proposed
drink. If the two disagree, check the linked preparations as
well. Check the town and branch of a cafe even if the post
tagged a place. A sign, recommendation or map result can
refer to another business.

- A continuous spoken list can supply several separate measures
  and a final action. A title across two lines can describe one
  drink. A second explicit title still starts its own recipe.
  A disputed linked preparation can stop quick confirmation of
  its parent. A withdrawal must stay out of the preparation steps.
- A cafe visit can supply an unverified name when no directory
  listing is available. Unverified names remain suggestions.
  A creator can withdraw a name, qualify just the location or
  say a stop was skipped. A proposed replacement needs its own
  supporting evidence. Indirect references and corrections
  across frames can still leave an old name on the list.
- The reader can check one unambiguous embedded subtitle track
  in a compatible movie, including timed text and WebVTT. A cut
  or malformed track can carry a warning without completing a
  recipe. External captions, internal subtitles, speech and text
  in the picture can disagree. Preserve their separate origins
  when comparing measurements, names and corrections.
- On a compatible phone an installed backup dictation model
  can read a public clip when the primary model has no suitable
  language or audio format. A backup result requires review.
  A missing transcript, no recorded audio and an incomplete
  check are different conditions. A silent picture does not
  supply speech. A missed correction can leave a convincing
  but wrong proposal even if the visible words are clear.
- A repeated share with no remaining proposals can still carry
  a warning for the same verified post. Compare the original
  parent and its parts before removing links to withdrawn items.
  Preserve the owner’s edits for review. Ignore a different
  account, creator, post or stale attempt.

**Controlled checks.** The enabled development build passed
1,236 tests across 25 iOS Simulator suites. Separate offline
exercises used invented inputs and simulated map results.
The counts below cover specific questions. The exercises
overlap and do not estimate performance on public traffic.

| Question | Result |
|---|---|
| Can a spoken recipe retain its title, measured amounts and method? | 890 of 952 after the full read and 887 after updating a preview. The earlier reader had 560 and 533. |
| What if quantities are spoken as words? | 312 of 396 retained the measures. 252 met the fuller check. |
| Does a later warning leave the quantities readable? | 144 of 144 warnings were present with all details and no quick confirmations after merging. The 144 other recipes retained their details too. Only 43 still offered quick confirmation after the merge. |
| What happens to the original cafe after a correction? | A stale suggestion remained in 12 of 178 cases, down from 98. All 238 comparison cases were unchanged. |
| What about different sources warning about the same recipe? | A separate 220-case exercise withdrew all 132 named targets in the final result and kept all 88 comparison cases. In 28 previews a later withdrawal was still unknown. |

**Actual media on the development Mac.** Local test movies
went through Apple’s media, text and speech frameworks and
both platform readers. The 67 movies included spoken clues,
silent images, conflicting instructions, timed text, WebVTT
and broken or oversized subtitle data. Each pair of readers
agreed. There were no automatic saves. The primary recognizer
preserved the amounts in six of six spoken recipes. It also
misheard a short action. Three of six spoken cafes were
recovered without a directory. These are small artificial
cases. Running both readers on the same movie counts once.

Repeating a subset of 33 movies with the primary language or
audio format made unavailable exercised the backup recognizer.
It returned text for 32, recovered three of the six recipes and
one of the six cafes, and offered no quick confirmation. With
both recognizers unavailable, three of eight controls still
showed suggestions from other sources. None was automatically
ready. These are Mac exercises. A phone’s installed models and
recordings can differ.

**First use of an independent 80-post test.** The inputs,
expected answers and grading criteria were locked before the
reader ran. The harness supplied fictional captions, page data,
timed evidence and map choices. This exercise measured extraction
and review. It did not test live access, recognition of pixels
or audio, or people using the interface. The reader had no
access to the answer key.

| After updating the preview | At least one useful lead | All targets useful | All details correct |
|---|---|---|---|
| 24 ordinary posts | 22 | 21 | 18 |
| 38 more complex posts | 27 | 23 | 14 |
| 62 posts with valid targets | 49 | 44 | 32 |

Of 18 negative cases, 13 produced no suggestion. The five misses
involved withdrawn recommendations or recipes. One withdrawn
recipe still offered quick confirmation. Four risky early recipe
selections cleared when the remaining evidence arrived. None
of the final 71 proposals had an automatic path, a selected
recipe or a chosen location. Seven positive posts produced
nothing without an incomplete flag. A successful read does
not establish that the result is complete or correct.

- The result included 27 useful cafes of 38 expected. Among
  32 clear locations, 22 appeared as options. Eighteen of 20
  recommended locations were right. Two were wrong.
- Thirty of 40 intended recipes were useful. Twenty-six were
  complete. The reader preserved 99 of 125 numerical portions
  and 65 of 78 ordered actions and times. Missing ingredients,
  disputed values, wrong units and incomplete preparations still
  matter. Check the original before saving.
- Replaying three older sets produced 41 of 68, 43 of 60 and
  40 of 52 complete positive results. The reader withheld 14 of
  16, 11 of 12 and nine of 12 controls. Those sets were used
  during development. A future run of the 80 is also a replay.

**Share sheet.** A URL-only test sender shared five public
TikToks, two Reels and two TikTok photo posts in the iOS
Simulator. A tenth run covered **Save when ready** on the tour.
All ten checks passed. The five videos showed reading status
after 4.6 to 5.7 seconds. Capturing the results took 19.6 to
139.6 seconds from tapping Mugshot. These are single test runs
that include automation overhead. The tour grew from two early
suggestions to 16 after resuming, with no location selected.
The checks for one cafe and one recipe included a relaunch and
a repeat share. They found the existing receipts. No paired
reader was used. The temporary sender was removed.

Replaying the text previously captured from eight photos
recovered four syrups and all 20 measured quantities. A tip
without a named target was missing from the cards. One drink
had a unit without a legible number. A Reel yielded six measured
ingredients but only one of two steps. The review screen
flagged the missing transcript. A separate tagged Reel returned
a cafe. The six older share checks in the walkthrough use
build 65 evidence. Build 66 passed development signing and
configuration checks. It was not installed or tested on the
owner’s phone.

**Limits and rollout.** The phone processes temporary public
media locally. The pilot contacts the platform and can send
place search terms to Apple Maps. The private import can
retain the proposed information, warnings, original link and
attribution. It does not add a raw transcript or video archive
to the library. The backup path does not install models, send
speech to an external service or require a paired computer.
Existing account boundaries, review actions and posting choices
still apply.

This is an enabled development build. These checks do not
establish coverage for every language, location, public post,
short link, device or app version. The original apps can share
different data from a test sender. The two cannot be treated as
equivalent. Production access, distribution, TestFlight and
owner acceptance remain separate.

### Checking corrections and retries in build 65

**What to try.** Share a public post that gives an amount in
the caption and repeats it aloud or in a picture. Compare the
name, amount, unit and steps. A quick confirmation should wait
if the post gives a conflicting dose or the draft missed a
measured ingredient. Read the warnings and check the original.
The reader can miss a correction or attach a number to a name.

- Spoken fractions, printed fractions and decimals can describe
  the same portion. Comparison does not change the stored recipe.
  A quantity introduced in a direction or an adjacent observation
  can also require review.
- An explicit withdrawal of a complete serving or visit can
  remove an untouched suggestion. A remark about one detail,
  an opinion or an ambiguous reference in a list is insufficient.
  A correction in a single description, shared caption or track
  stays with the subject it names. An excluded tag cannot replace
  an independently identified cafe. The reader preserves manual
  choices. A renamed drink can keep the edit with a warning.
- A cover without text differs from a cover that could not be
  checked. The latter can leave a result incomplete. An incomplete
  check with no matches can leave a link in **Saved**. **Check
  again** starts a fresh attempt. A new warning on a repeat share
  still applies.
- A provider can stop after the phone has verified the creator.
  With that request still active, **Saved → To review** shows
  **Check paused** and **Try again**. The next attempt must match
  the original post and creator. A cancelled task, an owner change
  or a newer edit prevents the late result from being delivered.

**Controlled checks.** A development build with the reader
enabled passed 1,172 iOS Simulator tests across 23 suites. A
separate screen check exercised a simulated interruption, retry
and reopen. The date, platform and link field were also checked
at the largest accessibility text size.

In 462 variations of fictional measurements, 231 pairs disagreed.
Build 64 offered quick confirmation in 60 of those cases.
Build 65 offered it in zero. Among 231 equivalent pairs, quick
confirmation was available in 228, up from 222. Three ambiguous
expressions still required review. The fixtures supplied the
observations, so these counts exclude speech recognition and
image decoding errors.

Ten earlier sets totaling 600 rows had one changed outcome. A
missing measurement gained a warning and lost its quick action.
A separate set of 100 unrelated and privacy controls stayed
empty. The 948 earlier variations on instructions and regions
retained the prior counts, including ambiguous results. These
repeated variations cannot estimate real import rates.

**Independent evaluation.** A separate reviewer sealed 72
fictional posts, expected answers and scoring rules before the
first run. Sixty contained useful material. A useful cafe
required the full name without an incorrect recommendation.
A useful recipe required at least half of the top-level doses
and a minimum of two correct. The stricter check required every
item, exact structured portions, direction and timing checks,
linked preparations, an appropriate address decision and no
extras. Directions were checked against predetermined words.
That test can miss a change in meaning.

| Fictional posts with cafe or recipe information | Useful | Strict |
| --- | ---: | ---: |
| Common | 27 of 28 | 26 of 28 |
| Challenging | 26 of 32 | 16 of 32 |
| Total | 53 of 60 | 42 of 60 |

The reader returned 31 of 34 cafe names exactly, recommended
the correct branch on 24 of 30 clear visits, captured 92 of
117 resolvable measures and kept 57 of 69 ordered actions
and times. Eleven of 12 controls stayed empty. One home setup
produced a false cafe suggestion. Seven of 72 posts had an
extra or incorrect assertion. These included a conflicting
address, two incorrect quantities and errors in title or type.

An early simulated confirmation could include two contradicted
measurements and a missing linked preparation. All three were
out of the selection after the full check. One of 14 quick
confirmations still had the wrong title and type, with a
warning. Nothing was ready for automatic filing and no venue
was chosen. All 72 survived a private round trip without raw
observation blocks.

The prior 64-post evaluation was unchanged, including the
three retractions that still left suggestions and the five
incomplete quick confirmations. The earlier rubric and inputs
differed. A comparison of those percentages would be misleading.

**Public link checks.** A private URL sender opened the
iOS Simulator share sheet with 13 TikToks and two Reels. The
share extension or the app read each link without a Mac
reader, login or pasted caption. All 15 links gave at least
one suggestion. A separate check deferred a tour with **Save
when ready**. It grew from two places to 16 in **To review**.
Choosing one listing left the other 15 unchecked. Two cafes
and one recipe component survived a relaunch and repeat share
without another copy. The checks used two isolated guest
libraries. No temporary movie remained.

On the five newest links a candidate was visible after 5.6 to
5.7 seconds. From tapping Mugshot to capturing a checked screen
took about 21 to 147 seconds. One earlier recipe needed about 42 seconds for
the first result. These are observations of one Simulator run.
The test did not start inside the social apps. Build 65 is
signed for development. Installation, checking the device
and the owner's manual review are separate.

An address could be missing, point to a different neighborhood
or disagree with another public listing. One recipe had six
measured ingredients but missed a spoken instruction when the
Simulator could only check the video frames. A photo recipe
kept a quantity unclear. These are suggestions to verify.

**Privacy and scope.** The reader uses the existing local
queue, library and directory boundaries. No new subscription,
upload, analytics event, storage field or distribution setting
is required. Title checks in the queue are specific to the
request and separate drink titles from cafe names. They are
cleared when the request finishes. The app and extension
binaries contained none of the 15 link identifiers.

A private, removed, restricted or changed post can return
nothing to a signed-out device. A visible location in a social
app might be absent from its public page. Short-lived signs,
small text, unclear audio and an unavailable language model can
leave gaps. A picture without identifying text cannot establish
an exact business or quantity. These checks do not prove
coverage of other posts or permission for general distribution.

### Checking directions and regions in build 64

**What to look for.** Share a public post with an active private
library. If the steps start on the same line as the ingredients,
check that the first action and its timing made it into the
method. Try a post that names a shop and its town in one place.
If two regions disagree, check the location before saving. A link
in Saved alone is still a bookmark.

**How it works.** A transition within a measured caption can
introduce a preparation. This path requires a distinct heading,
at least two different measured ingredients, a recognized action
and evidence of preparation. It checks that the list accounts
for the stated measurements. A timer is separate from the
amounts. A clearly measured addition uses the normal ingredient
and conflict checks. A phrase with alternatives or an unaccounted
dose can still lose detail and require editing. Recovering an
instruction this way never authorizes automatic saving.

For a single shop, the reader can use a two-letter region
immediately after the stated town. The store, town and region
must occur together. A caption, subtitle, spoken line or sign
can supply that visit. The code only filters results locally.
A listing for another city does not qualify because a district
there shares the town name. A confirmed disagreement between
two references to the same visit can take an early address
out of consideration, including after **Save when ready**.
The reader does not replace a manual choice. If only a namesake
survives in another region, a clear visit can still leave
the name and town for review. A request to withhold a location
takes priority.

**Controlled checks.** In the iOS Simulator, 1,146 tests passed
in 23 suites. In separate offline checks, the same reader
processed fictional observations and listings through both
platform paths. The counts below include variations on the same
material. None estimates accuracy on a random public post.

| Controlled input | Build 63 | Build 64 |
|---|---|---|
| Both steps and the expected amounts when a command ends the list | 0 of 240 | 240 of 240 |
| Same content with a period separating the sentences | 240 of 240 | 240 of 240 |
| Unrelated endings added as a step | 0 of 108 | 0 of 108 |
| Correct name, town and exact set of eligible listings across four sources | 120 of 360 | 360 of 360 |

All 192 ambiguous caption variations stayed out of quick
confirmation. In 24 region conflicts the new reader kept a name
without suggesting an address. Another 18 same-name businesses in
different cities lost the ineligible address while keeping the
visit. Forty-eight requests to withhold an address or statements
about a residence produced no place.

An unchanged replay of the prior 56-post blind set still had
38 useful results among 48 relevant posts, 27 with all leads,
portions and instructions. All eight unrelated posts stayed empty.
The earlier failures, including a wrong-city shortlist, remain
possible. A Mac run on nine test movies with local speech and
Vision returned suggestions on all seven relevant movies and
neither unrelated one. It still missed a preparation step.

**New independent check.** A reviewer wrote and sealed 64
fictional posts, expected answers and grading rules before
running this build. The test used supplied observations and
fictional directory entries. The sample and rubric differ from
the prior blind sets, so the percentages cannot measure a trend.

Of 52 relevant posts, 48 produced a useful lead, 45 had every
shop and measured portion and 41 also had every instruction.
Forty met the complete standard without extras. Of 109 expected
portions, 102 were correct. Three were missing, three stayed
embedded in the ingredient name and one kept an earlier measure
with a conflict warning. Five of 14 quick confirmation buttons
appeared on incomplete drafts. Four unrelated posts and four
textual privacy controls stayed empty. Three of four withdrawals
still produced suggestions for review, one shop and two recipe
drafts with warnings. No row was selected automatically. This
does not establish private-account access or platform coverage.

**Links in the iOS share sheet.** A test sender passed only a
public URL to Mugshot in a dedicated iOS Simulator with no Mac
reader. The five recent TikToks produced four individual places
and a tour. First status appeared in 4.8 to 6.6 seconds after
tapping Mugshot. Capturing the checked screen took around
20 to 144 seconds from the same tap, including automation time.
The tour grew from two suggestions to 16. An unresolved address,
a choice between branches and a street-number disagreement remain
reasons to check the original.

One Instagram Reel produced a location and the other a syrup.
The saved component had six measured ingredients, a single
simmering instruction and a creator credit. The Simulator missed
the later spoken instruction. A pair of TikTok photo posts
produced four separate syrup drafts and a latte. The saved
component and one chosen cafe survived relaunch and repeat sharing.


Choosing **Save when ready** during a second read of the tour
kept the request in Saved. Reopening the app took the same
request from two suggestions to 16 in **To review**. None was
selected until the test picked one. That choice left the
other 15 unchecked. The tour added no places to the library.

Six earlier TikToks also returned suggestions. One recipe needed
around 48 seconds for the first result. The waiting screen has
its own **Save when ready** action. In the separate test library,
a second cafe kept its chosen listing after a restart and a
repeat share. These 16 Simulator checks used an isolated sender.
No movie remained in the test inbox. The development app and
share extension passed signing and configuration checks. An
iPhone run of this build, owner acceptance, shares from the
actual social apps and TestFlight remain unverified.

**Privacy and scope.** This change uses the existing private
review rows and the same bounded directory queries. It adds no
paid provider, media storage, new field in the saved format or
distribution entitlement. An audit of the change and the signed
reader binaries found no literal identifiers from the 15 test
links. Matching general observations still cannot ensure a
complete result. The source may supply only part of a caption,
omit the location, refuse a request or return inaccessible
media. Text recognition can miss a sign or read a digit
incorrectly. Background artwork alone may be insufficient
to identify a business or ingredient. The availability of
local speech recognition also affects the result.

### Checking shared titles, signs and recipe cards in build 63

**Keep the business tag separate from a private address.**
The speaker can point to a shop’s posted address. Keep the
original cafe for review only if a video frame shows the shop,
numbered street and town together within five seconds of each
reference. Repeated speech and subtitles count as one source.
A thumbnail alone is insufficient. An explicit request to
withhold the location, residential language or a conflicting
street can still rule out the shop. The disputed text must
never become a new Maps search. A region after the town can
disqualify a different listing with the same name. Check the whole town,
even on a sign that starts with words before the street number.
A number such as a follower count cannot supply the street.

**Follow the movie and the share separately.** A thumbnail has
no timestamp in the movie. It can disagree with an amount or
warn against a save. A second recipe needs measurements and a
method of its own. A heading alone cannot borrow the movie’s
ingredients. A complete recipe in a long title can appear beside
a cafe in the post. Check the entire accepted title for a
warning. Never use a later address in the title to extend the
place search. A repeat can bring new warnings.
Choose **Update check** to apply
them or **Keep current check** to leave the request alone.
Completed and edited items keep their previous choices.

**Treat a possible fraction as a question.** Two text readings
can agree on a whole number and miss a printed fraction.
The reader can inspect a small crop in memory for a diagonal
between offset figures. It can flag the original reading for
review. It cannot supply a new amount. A correction can also
mention several preparations and doses in one sentence. Compare
each with the named recipe before applying a warning.

When a printed card tilts, the reader can measure the slope
across several aligned rows before pairing each item with its
amount. Keep the original location of the row on the frame.
Check the recovered reading even if the columns line up. A
correct pair can still contain the wrong digit. Localized
measurements need the same heading and direction cues as
straight cards. Keep the internal review mark out of the
ingredient name.

**Checks on controlled examples.** The original iPhone miss
was reproducible by adding a spoken reference to a tagged
address and a matching business sign. In a private replay,
all eight combinations of frames, speech and subtitles kept
the tag. On 744 synthetic variations, all 160 matching business
examples kept a suggestion. All 576 cases with a warning or
missing corroboration withheld it. Eight ordinary controls
remained unchanged. Another 192 checks paired plain and
prefaced addresses. The reader kept all 80 matching signs for
review and withheld 112 with a different town or region. These
checks supplied observations directly.

A separate Mac trial used the same OCR readings before and
after the fraction check on 900 new synthetic images of 180
recipes. Among drafts offered for quick confirmation, wrong
quantities fell from ten to seven on the Instagram route and
from eleven to nine on TikTok. Each route kept 326 correct
quick drafts. The changed results went to review. This
comparison measured the extra fraction check in isolation.
The same cards went through both routes. Faint text and
rotated cards remain difficult.

Across 1,224 synthetic cards, all 441 newly aligned rows paired
with the intended amount column. Of those cards, 448 were set
aside before evaluating the alignment rule. Those 448 included
176 recovered rows, with no pair across an empty row or into a
neighboring column in the negative examples. The same cards
later helped diagnose reading errors. In 72 further formatted
controls, all 216 ingredient, amount and unit combinations were
correct on each of the frame and photo paths. A printed mixed
number can still be read as a smaller fraction. These changes
alone never qualify a card for direct confirmation.

**New blind check.** A separate reviewer wrote 56 fictional
posts and an answer key before seeing results. On prepared
text, observations and fictional map listings, 38 of 48
relevant posts returned a useful result. Thirty-five had all
requested leads. Twenty-nine had all portions with no extra
rows and 27 also had complete methods. The eight unrelated
posts stayed blank. Only 12 of 48 also met a stricter rule that
required choosing every uniquely resolvable branch. Of 32 places,
25 had a useful suggestion. Of 29 definite listings, 22 appeared
in the options and 18 were recommended. None was selected. One
shortlist contained only a different city. Of 30 recipes,
22 were useful, 16 had exact portions and 14 also had complete
methods. None of the posts qualified to save automatically.
This does not establish the error rate of unattended saves.
The check did not exercise platform access or media recognition.

Of the 48 relevant cases, 10 of 16 with only the caption
gave a useful result. Eight also had every lead, portion and
step. With more clues, the corresponding counts were 28 and
19 of 32. These are different examples. They cannot establish
the effect of adding a particular source. Across all recipes,
69 of 91 measurements retained the correct amount and unit.
The drafts kept 31 of 55 preparation actions. Six cards picked
up extra ingredient rows. These scores include a disputed
measurement that received provisional credit.

**Media checks on Mac.** Apple speech recognition and Vision
returned useful suggestions for seven relevant short movies
and none for two unrelated ones. The recognizer missed a
steeping step. On 33 rendered recipe cards, 133 of 138 measured
portions were exact on each platform path. Five remained blank.
Twenty-nine cards had all portions correct. A harder diagnostic
card kept five of nine portions. Three remained blank and one
ingredient was missing. These tests supplied files locally.

**What ran on iOS Simulator.** The 1,133 focused tests passed
in 23 suites. Three separate UI runs checked a repeated share
with a new warning. Declining left the pending request unchanged.
Accepting updated it once. Repeating reopened the same revision.

A test sender opened the iOS share sheet with only one public
link at a time. Five new TikToks returned four individual cafe
suggestions and one list of 16 possible stops. First status
took 5.6 to 5.8 seconds from tapping Mugshot. A result screen
after checking the video took about 19 to 140 seconds from
the same tap, including the test's own delays. The first two
places on the tour grew to 16 both in the sheet and after
**Save when ready**. The app resumed the request on opening.
Choosing one location left the other 15 unselected. The test
kept this list in review. One name lacked a map result,
another had two plausible branches and a suggested street
number differed from a city record. The listings were checked
separately and never supplied to the reader.

The two Instagram Reels produced a tagged cafe and a syrup.
The Simulator checked frames and missed the spoken step
after cooling. The saved syrup had six measured ingredients,
one instruction, one version and the creator credit. Two
photo posts produced four syrup drafts and one latte. An
uncertain amount in the latte remained open.

Six more TikToks returned suggestions for recipes, components,
individual places and a tour. The slowest first result, a
syrup, took about 44 seconds. This brings the total to 13
TikToks and two Reels. Two confirmed cafes and the syrup
each survived relaunch and a second share without duplicates.
The isolated guest libraries were restored. The tests found no
pairing, requests to a Mac service or leftover movies. The
sender and reader never received an expected answer. A
suggestion is not proof of a complete or correct result.

**Two further caption checks.** In a separate set of invented
examples a direction after a measured list and a comma could
disappear. A town followed by a two-letter region could lead
to a listing in a different region. Both issues need separate
checks. The remaining uncertainty can be visible only when
comparing the result with the post.

**iPhone status at this checkpoint.** Development 0.5.3 (63)
passed local signing and configuration checks. This build has
not yet run on the physical phone. The last verified development
installation was build 62. The on-device comparison below still
belongs to that earlier build.

The tests do not establish what the original apps supplied on
a new share, full extraction, physical acceptance, release access
or TestFlight readiness. The direct reader remains a private
development test.

### Checking the evidence for each recipe and place in build 62

**Follow each source.** A caption, tagged place, accessibility
description, cover, slide, subtitle and locally recognized word can
supply different parts of an import. The early suggestion can change.
A short note about when someone had a drink can leave room for the
speaker to name it. Check a narrated serving against the images and
caption. A partial list with the same doses and no method may belong
to the same drink. Two complete preparations with independent titles,
methods and ingredient lists may be separate recipes. Check the
spoken one before saving. Keep a shared ingredient with each recipe
on a series of cards. A directed correction can affect just one card.

**Check the amount.** A separate garnish can accompany a measured
dose without borrowing it. A step can describe assembly order without
adding every word to the ingredient list. A street number can look
like a weight. A repeated column of printed quantities can prompt a
second reading of the amount from a narrow crop. A conflicting fraction can leave a number
blank. A different whole number or an unexpected percent sign
beside the same unit can put the printed number into review.
Both readings can still be wrong. Photos and frames can carry readable signs, menus,
labels and captions. A picture of a drink by itself cannot establish
a recipe or an exact dose.

**Check the location.** Ordered stops can share a town across a
caption, photos or timed lines. A short visit can provide a shop
name, street and town in different sentences. A conflicting town
can leave a name to look up without carrying the preview's address
into Saved. A matching district can support the city. When two
listings have the same name and town, a printed region code can
rule out a conflicting listing. Missing details, multiple branches
or different labels for the same area can still need a decision.
Keep choices the person has already made.

**Check before writing.** When audio is present and neither
transcription nor published subtitles were available, keep an
otherwise automatic result for private review. If you see **Video
frames checked**, the reader had images but no transcript. If a second share
of the same link adds an explicit warning while a request is pending
and untouched, use **Update check** to apply it. **Keep current
check** leaves that request unchanged. A previous receipt can
reopen without another download. Edited and completed items do not
get replaced by a repeat share.

**What the checks found.** One reviewer recorded expected results
for 60 new fictional posts before running the reader. Of 50 posts
with a cafe or recipe, 33 had at least one useful detail. Thirty
had all expected place suggestions and complete recipes where
applicable, with no extras. Eleven met a stricter requirement
that included a committed or automatically ready place. All seven
clear location tags gave the correct recommendation. One of three
tours had every stop. The reader detected 24 of 30 expected recipes
and completed 18. It missed 22 of 99 ingredients and 24 of 102
ordered actions. Seven unrelated posts stayed empty. Three posts
with conflicting evidence had no automatic saves. One favored a
different branch than the tag. These are results on supplied
text and test listings. They do not measure public access,
recognition quality or a write to a library.

On 1,248 generated cards with 5,985 printed quantities, Apple
Vision sometimes read a fraction as a whole number. A second
check sent 19 more incorrect drafts and one more correct draft
to review on each route. Of the drafts still offering quick
confirmation, 32 Instagram and 34 TikTok examples on this set
contained an incorrect number. No automatic saving was eligible
in this exercise. Always check printed doses against the post.
The cards use synthetic images and measurements on a Mac.
The two routes use the same images.

**What ran on the iPhone.** A separate signed reader used the
same import sources and an isolated library. All five TikToks
and both Instagram Reels showed a first result in 0.7 to 2.0
seconds. Full checks took 4.0 to 41.1 seconds. Six links produced
suggestions that reopened on the same private record. A seventh
lost its tagged shop when the transcript and on-screen address
were read together. The Simulator retained that shop. A syrup
had six measurements in both runs, two instructions on the
phone and one on the Simulator. The real phone also returned
16 possible stops on a tour, including an unresolved name and
two options for one stop. No one confirmed the whole list.

The helper was removed. The development app launched in place
on the phone with all 51 checked private files unchanged. The
separate production install was unchanged. This did not verify
sharing in the native source apps, haptics, owner acceptance or
TestFlight.

**What ran in the Simulator.** The focused checks passed 1,110
tests across 23 suites. A URL sender used the system share sheet
with 15 public links across two isolated runs. Two confirmed
cafes and one component survived relaunch and a second share
without an extra copy. One deferred tour grew from two
suggestions to 16 in private review. Separate checks covered
keeping a pending read, applying a new warning and repeating
the same warning. The tests used no paired service. They do
not establish that every link will open or return every detail.

### Checking the address and the serving in build 61

**Which cafe.** The location tag can use a name that differs from
the directory listing. Keep the tagged name visible while the
person checks the listing. Saving uses the chosen listing. A district
can occur in multiple towns. Compare the stated town and street
before narrowing the choices. Keep uncertain branches in review.
An ordered coffee guide can identify stops even when the platform
removed line breaks. A break in numbering, a change of city, a
menu or a credit can stop the list.

**Which drink.** Keep a recipe title separate from the invitation
that introduces it. Compare a spoken shot count with the written
serving. A timer alone cannot supply an espresso count. For a clear
column of ingredients, check up to two alternate readings of a
short printed quantity from the same image. A conflicting fraction
can leave the amount blank. When a number is missing but its unit is
clear, show the unit with **Unclear**. A withdrawal, a cut-off
instruction or another product with the drink's name can require
review. A clear label can still be misread.

**What stays private.** Check available subtitle tracks for
requests to withhold a location before looking up a tagged place.
An inline time must stay inside its cue and preserve word and
number boundaries. A late warning can remove an earlier result.
When separate short links resolve to the same post and owner,
compare the completed read with the untouched pending preview.
An enriched or recovered result requires private review. Preserve
prior decisions and keep raw observations out of saved receipts.
Reuse compiled expressions during one interpretation within fixed
limits. The app does not store a history of those expressions.

**Verification.** The Debug candidate passed 1,042 tests across
23 iOS Simulator suites. Across 521 synthetic images per platform
in a separate offline comparison, ten recipes with a wrong number
still offered quick confirmation on each route. None of these
images led to automatic selection or saving. A separate exercise
with 48 unfamiliar posts found 31 useful results among 40 relevant
posts, including 16 complete results. Four of eight quick actions
missed a detail under strict review. One unrelated post produced a
review suggestion. Results apply only to those controlled sets.
Direct imports remain limited
to the private development pilot.

### Reading coffee guides and recipe cards in build 60

**One list, one destination.** A creator can name the town and
describe a list of cafes once. Check the order of the stops within
each source. Require agreement between lists and a matching coffee
business in the stated town. Keep a drink recommendation apart from
the location. A change of subject, competing town or possible private
address can withhold the search. A list can still miss a business.
An inferred guide entry alone cannot select a branch.

**Signs and speech.** When local speech recognition returns reliable
word times, match a named visit within a longer utterance to a nearby
sign. Require the words of the shop name in order. An old sign or
a disagreement about the town cannot establish the location. Use
the whole utterance when word times are unavailable. The extra
timing and confidence values stay in memory for this read.

**Caption ownership.** Check claims about the post and creator
separately from the caption's own identifier. A public Reel can
identify a coauthor. A warning about a private place can span
multiple runs of the TikTok caption. Do not join those runs to
create a recipe or a place.

**Recipe cards.** A card can have separate columns for ingredients,
numbers and units. Check their alignment and the context of the
card. Preserve a legible ingredient without a number if digits
could have merged with a fraction. Compare a second measurement
for the same serving with the original. Use 5 ml per teaspoon and
15 ml per tablespoon for this comparison. Keep the creator's
measure. A conflict, an uncertain amount or an unmatched addition
can require private review.

**Verification.** The development candidate passed 996 tests in
22 iOS Simulator suites. In a separate macOS replay of 33 rendered
cards, both platform readers kept 134 of 138 amounts exactly and
left four blank. A separate comparison of two generated movies
varied the timing of the sign. Across ten local replays, the six
aligned visits added a matching listing for review. The other
four added no late match. These are controlled examples.

The independent 48-post exercise still included an unrelated
suggestion, missed stops and incomplete recipes. A successful
read does not guarantee that every ingredient, address or
instruction was captured. The direct reader is still limited
to the private development pilot. No release or iPhone
acceptance is implied.

### Reading alternate descriptions in build 59

**What belongs to this post.** TikTok can split one caption into many
text runs. Repeated words, blank entries and runs already present in
the complete caption do not consume the eight available alternate
versions. A unique longer version can complete an explicitly shortened
caption. A claim about a different author or post cannot complete it.
Keep a full original when translations differ and never combine their
ingredient lists. Check conflicting doses for the same preparation
and serving size. A conflict requires review.

Keep a visual description with its own video, cover or slide. A
description that contains a link cannot add a location or ingredient.
A warning in that text can still withhold a result. If a description
is too large, malformed or ambiguous, keep the read incomplete and
withhold inferred place searches. A blank category on a location
can fall back to another category on the same tag.

**Directions.** A complete reading can recover measured additions to
a single written serving from its directions. Require shared measures
or a matching title with a shared measure. Do not transfer ingredients
between separate preparations, change the written instructions or offer
the expanded drink for automatic saving. An interrupted read cannot
authorize additions. These changes use the existing private review
flow and require no new network destination or persistent media.

**Verification.** An earlier candidate lost a location when a complete
caption had more than eight formatting runs. The corrected candidate
passed 967 tests in 21 iOS Simulator suites. The new cases include a
late privacy request, a shortened caption with competing completions
and different doses after many empty fields. A fresh URL-only
Simulator share of the failed post yielded a place in 5.8 seconds.
After 56.4 seconds, the matching sign and different neighborhood
labels were visible for review. No address was selected. The test
used an isolated guest with no paired Mac reader and left no movie.

In an isolated replay of generated posts, the reader recovered all
96 supported additions and 102 controls kept their previous behavior.
The separate 48-post
challenge still included missed information and one unrelated
suggestion. Compact decimal doses remain a reason to check the source.
These checks do not establish iPhone acceptance or broad coverage.

### Checking visits and amounts in build 58

**Coffee stops.** On the final read, look for a named coffee business
in the creator's description, accessibility text, a sign, a slide,
subtitles or speech. A clear destination for the whole tour can
apply to several stops. A town attached to one shop does not
establish the location of the others. A change of town can end
the earlier context. Preserve the order of stops and any earlier
address choice. A tag or earlier verified match takes priority.

A supplementary search needs a town, a business name and a
corresponding local coffee listing to suggest an address. A clear
visit without a town can leave the name in private review. Check
for conflicting places, requests to leave a place out, credit lines
and receipt fields before a lookup. Reuse a previous search in
that read and bound additional searches. Keep the first retry
for an interrupted video even when the caption supplies a name.

**Drinks.** When a direction includes a measure missing from the
recipe, check for a changed amount, a separate preparation or an
extra ingredient before offering confirmation. Retain the written
ingredient when the evidence conflicts. An alternate amount on a
bullet should stay with its own ingredient. Several common units
and ingredient phrases in French, Italian, Portuguese and Spanish
can now stay together. Review ambiguous decimal separators.

**Limits of the checks.** The iOS Simulator run passed 951 tests in
21 suites. In 324 simulated visits containing 510
expected stops, the reader returned 468 correct directory matches.
It also offered 18 additional names without addresses. There were
no automatic selections. Of 448 separate simulated checks for
unwanted searches, two still sent a search to the test directory.
The same ambiguous city label appeared on both platforms.

On 33 rendered recipe cards, local recognition and parsing matched
134 of 138 expected measurements. Four were missing and three
unexpected ones appeared. On a separate, independently graded
set, 20 of 30 relevant posts yielded a useful result and six met
all the requirements. One of six unrelated controls still produced
a suggestion. One recipe offered confirmation with a missing
measurement. Review results against the original before saving.
These are development checks with simulated posts. They do not
establish live coverage, device acceptance or distribution approval.

### Reconciling a caption and its media in build 57

The direct reader still runs on the device in the private pilot.
The platform link identifies the post. Every suggestion needs
evidence in that post or a matching place listing.

- An explicit cafe description can precede or follow the business
  name and town. When an exact local cafe matches the place and
  any named district, prioritize it over same-name results in
  other towns. Preserve relevant alternate postal addresses and
  multiple branches. The choice of address can still require review.
- In a roundup, compare a spoken omission with the neighboring signs.
  Leave out the place the creator skipped. A different, legible shop
  in that scene still needs a matching local coffee listing and the
  reader's choice of branch.
- Keep a drink on its own card if a following card describes a
  preparation with a separate method. An explicit dose can connect
  the two. A new recipe, a different source or conflicting doses
  can invalidate a connection.
- A matching title and at least one shared dose can identify a
  continuous ingredient list. Verify additional measures against
  the serving and check for alternatives or contradictions. Leave
  uncertain additions out of quick confirmation. A missing amount
  stays missing. A level spoon and a rounded spoon are different.
- A subtitle can end after a unit or in the middle of an instruction.
  Join unfinished phrases without combining separate measured rows.
  Keep an ingredient the speaker adds without an amount, and keep a
  batch quantity out of a single serving. If a later statement changes
  the dose, show the disagreement once on the original ingredient.
- On an untouched preview, compare all existing ingredients, amounts,
  steps and saved links before adding details. Keep open edits and
  confirmed choices. A new warning can return a draft to private review.
  The evidence that connects an opening card to the finished drink
  lasts only for the current read. A subsequent visit cannot infer it
  from a previous save.

The local iOS run passed 922 tests across 21 suites. A separate offline
comparison combined written directions, subtitles, narration and cards.
The 540 connected examples retained all 2,050 expected measurements.
An additional 108 examples with no clear connection offered neither a
quick confirmation nor an automatic save. These examples exercise
specific reading rules. On a separate set of 33 rendered cards, local
text recognition and parsing preserved 134 of 138 measured portions,
missed four and added three. Some signs still lacked a town. These are
development checks, with no new iPhone or distribution acceptance.

### Keeping a preparation with its drink in build 56

The direct reader is still a private development test. The same rules
apply to all eligible links. The platform, creator, post ID and URL
identify the source. They do not supply a recipe or cafe answer.

- Check short ingredient lists for missing and alternative amounts.
  A pinch, an unmeasured ingredient and a choice between two
  measurements mean different things. A broken list can require
  review even if the rest looks complete.
- Keep resting instructions with their preparation. Look for a named
  amount of that preparation in a second serving. A heading can be
  displaced by a title above it. A unique section and dose may
  support a link for review. A missing slide or a long cut can leave
  two independent cards. Do not move an amount or step over that gap.
- An untouched preview can become one drink when the full result
  contains the identical preparation with the same measured use.
  Keep an open editor, changes, exclusions and completed saves intact.
  A later warning after early confirmation can return the draft to
  review. Incomplete readings cannot silently approve a drink.
- Look for a named shop in a recommendation, including the town
  before the name, a location in parentheses and the city above
  a tour. Keep the first stop separate from the city even when the
  speech transcript has no period. Reject menu and product language
  as location clues. An unverified visit still needs confirmation.

On December 26, 2026, build 56 passed 880 tests across 21 iOS
suites and 31 companion checks. In a separate Simulator run, an
isolated URL sender presented the system share sheet for five public
TikToks, two Reels and two photo posts. All ten scenarios passed.
The five TikToks showed an initial suggestion in 4.7 to 5.7 seconds
and finished in 27 to 151 seconds. A confirmed cafe and a six-ingredient
component each survived relaunch and repeat sharing once. No development
bridge was paired. No temporary movies remained. The Simulator read
one instruction for the component. The earlier phone run heard another.
These are separate from sharing inside either social app on the phone.

The tour expanded from two possible stops to 14 in private review
after leaving the sheet. It also ended at 14 with the sheet open.
An earlier build returned two more supported stops. A rejection near
two independent labels can hide both. A successful save and reopen
does not establish complete extraction.

One first run used 60 new fictional posts and simulated listings.
Of 50 relevant inputs, 42 met the full rubric and seven gave partial
results. Ten unrelated controls stayed empty. Three automatic candidates
and 11 quick confirmations passed review. On a harder replay, just
seven of 30 relevant posts met the full rubric. Some useful drafts still
lost a measure, a drink beside a component or a link to its method.
Three incomplete recipes could be confirmed too easily. The signed
build has not passed device or owner acceptance.

### Checking the whole reading in build 55

One shared URL starts the same on-device reader for the share sheet
and Saved. What it can read varies by post and device.

- Check the material available at each stage for requests to keep
  a place private, clearly fictional places and mixtures that are
  not intended for drinking. Check before shortening the text for
  matching. A later warning can remove an early suggestion. An
  independent drink or place remains eligible for review.
- Keep complete sentences from long speech segments with their
  original timestamp. A decimal point stays with its measurement.
  Do not guess a second or a quantity from an incomplete fragment.
- Separate the action from the named shop. Skipping breakfast and
  skipping a cafe have different meanings. A short printed title
  can have opening hours after the name and town. Do not use a
  schedule, two competing towns or an unrelated title as the city.
- A shop visit and a measured drink can coexist. Keep an explicit
  visit available to check even if no local listing comes back.
  Identical lookups within one read share a response. Apply each
  candidate's address, branch and confirmation checks independently.
- Check for corrections across the caption, subtitles, speech, image
  text and photo descriptions. Preserve the draft. When the correction
  is ambiguous, ask for review. A serving can refer back to a separate
  recipe, including a tea or other drink. An uncertain link should
  stop the related cards from saving automatically.
- When two pending shares verify the same post and creator, a
  successful reading can fill in an earlier timeout in either
  order. Keep both shares' restrictions. Leave different posts,
  conflicting attributions and personal edits alone.

Build 55 passed 863 focused iOS Simulator tests in 21 suites and
31 companion checks. In a repeat of a 48-post exercise, two missed
corrections now raised warnings. Both remained partial readings.
In a separate 36-post replay, one drink still qualified for unattended
saving without a necessary preparation. This was an intermediate
development check. It was not installed on the owner's phone.

### Reviewing incomplete posts in build 54

The same on-device pilot still requires an eligible public response.
The share extension and Saved use the same reader.

- Look for a visit with a named business even when the name comes
  before the verb. A short title can give the place and city in either
  order. Use a separate location card near a single named visit only
  with matching local directory evidence. Do not borrow the creator's
  hometown, a distant address or the remainder of a personal handle.
  Product packaging, opinions and negated visits can resemble venue
  labels. A review suggestion can still be wrong.
- A spoken or written tour can name stops without numbering them.
  Keep the order and check each listing independently. When a heading
  supplies the city and individual stops give districts, keep those
  district clues for manual review. A route does not prove a branch.
- Check the individual descriptions in a photo set even if a slide
  repeats the description of the entire set. A later warning can stop
  a cafe lookup. Keep a separate measured recipe from the caption for
  review if the first image is missing. Never join through a missing
  slide.
- Read a single whole-cue [WebVTT speaker label](https://www.w3.org/TR/webvtt1/#webvtt-cue-voice-span)
  or a bounded language tag without treating the label as a place.
  Keep the words and timestamp. Reject ambiguous speakers, unsupported
  markup, URLs and bad timing. If an advertised subtitle track yields
  no usable cues, retain useful details for review. A platform can
  still omit a track entirely.
- If a second pending share reaches the same verified post after the
  first timed out, recover useful suggestions under the first entry.
  Respect both sets of warnings. Never move a result between people
  or use an unverified link to replace an existing bookmark. A canceled
  search or account change stops the read without recording a failure.
- Match repeated ingredient labels to aligned measures in the same
  image. A mixed fraction can lose a space in text recognition. Leave
  an ambiguous detached quantity unassigned. Amounts can still be
  misread or missing, including on sharply photographed cards.
- A serving may use part of a named batch just before the heading for
  the drink. Require a measured use. A correction, storage instruction
  or uncertain reference cannot establish how much to pour. Check
  related drafts for a serving split across two cards before automatic
  saving. If a full drink contains the exact untouched preparation
  shown in a first preview, keep one linked draft for review. Protect
  any open editor or earlier choice. The [recipe guide](HOME_RECIPES_IMPLEMENTATION.md)
  explains what to check.

Build 54 passed 840 focused iOS Simulator tests in 21 suites and
31 companion checks. In a separate offline exercise, a reviewer
fixed the expectations for 48 fictional posts before running the
reader. Of 40 relevant posts, 30 were complete, nine gave useful
details with gaps and one was empty. Eight unrelated posts returned
no suggestions. Two corrections were missed. Another independent
set of 36 posts still exposed an incomplete serving that qualified
for automatic filing. These exercises used simulated listings.
They measure different kinds of post and do not establish a rate
for real shares. Build 54 was an intermediate development check.

### Reading cards and addresses in build 53

This development change applies to the same approved direct shares.
It adds no provider, server, credentials, device permission or release
capability. The public source must still return material for the post.

- Keep the caption, each image, its description and the two speech
  sources separate while finding recipes. Check an explicitly titled
  preparation against the measured amount named in the drink. Preserve
  an earlier list, method or conflicting title. If an assembly heading
  repeats the cover, keep the original name. A second recipe still
  needs independent evidence.
- Pair an ingredient and a separate amount only within a consistent
  card. Keep the decimal separator when removing a step label. An
  incomplete pattern can lose a dose for review. Do not move that
  dose to the next ingredient. A menu, nutrition panel, tool size
  or address is insufficient evidence of a serving.
- A distinct complete recipe in a photo description can appear with
  an existing drink or cafe. A single tutorial can span descriptions
  with consecutive visible step labels or explicitly connected sections.
  An unrelated thumbnail cannot complete the recipe. A disagreement
  with a measured list or a title can stop automatic filing.
- Two successive views can show a single scrolling recipe when
  several rows, including a measurement, reappear at the same edge.
  A shared heading or a single amount is insufficient. A measured
  serving on one track can link to a separate named batch when the
  nearby method clearly identifies the same serving or preparation.
  Require review when joining these clues. Keep a word repeated in
  the subtitles and the local transcript available to both readers.
  A late failure can leave finalized speech in a partial reading.
- A failed download cannot approve a drink on the strength of its
  caption. A list of measured ingredients may still be useful without
  steps. The person can check it before saving. Keep the one existing
  connection retry. Check the original post and creator even when a
  previous download stopped before reading the first frame. Two links
  to that post must respect the restrictions from both pending shares.
- Compare written and visible addresses with the tagged name, city
  and district. Keep separate stops in order. A house number is useful
  when only one card can fill the gap for one branch. A blank line,
  unrelated location or competing branch can break the association.
  Preserve the person's earlier confirmation and keep an inferred
  branch unselected. A public address on a sign still needs an exact
  matching coffee business in that city before suggesting a listing.
- Automatic Apple Maps requests omit the street. Use a business name
  and available neighborhood and city, then compare street details
  locally. Check [the data flow](REAL_DATA_FLOW_STATUS.md) for manual
  searches, incomplete reads, private warnings and retained fields.

#### Reading checks for build 53

Development 0.5.3 (53) passed 817 tests in 21 iOS suites and 31
companion checks. A sender in the iOS Simulator shared nine public
links through the installed extension without supplying a caption or
pairing to a Mac reader. All ten journeys passed. The first suggestions
for five TikTok videos appeared 4.7 to 5.7 seconds after selecting
Mugshot. The full check took 27 to 144 seconds from test start,
including navigation and inspection. Two neighborhood conflicts remained
unselected. One deferred tour grew from two to 16 possible stops.
These were suggestions, not verified destinations.

The other links were two TikTok photo sets and two Instagram Reels.
A confirmed cafe and a six-ingredient preparation each survived a
relaunch and a repeat share without creating a second copy. The
Simulator showed one instruction for the preparation. The earlier
phone check heard two. No temporary movie remained. The development
app and extensions passed signing and configuration checks. This
run does not verify an iPhone launch, source app taps or haptics.

A separate first run used 36 previously unseen fictional posts,
18 per platform. A reviewer fixed the answers before testing.
Of 30 relevant posts, 19 yielded a useful clue and seven were complete.
Only two of six mixed posts returned both a place and drink. One
unrelated post out of six produced a suggestion. Four of four tagged
venues were recognizable, compared with two of 20 untagged ones.
None of four tours was complete. The reader found 15 of 18 drinks,
46 of 60 main portions and one of five linked preparations. One drink
qualified for unattended saving even though its preparation appeared
separately. The test used a simulated directory and no live library.
Its rubric includes whether the right listing remained available.

Replaying the 48 fictional posts from [build 52](#separating-recipes-in-build-52)
yielded 17 complete results, 14 useful with corrections, two with clues
in the wrong fields and seven without a suggestion among 40 relevant
posts. One of eight unrelated posts still produced a suggestion. No
result in this set qualified for automatic saving. The same inputs were
used again, so these numbers describe a regression check.

The scorer matched 22 of 30 cafe names and three of four complete tours.
All 18 suggested listings matched the expected business among 27
resolvable stops. It recognized 18 of 24 drinks, 60 of 91 quantities
with units and 66 of 89 actions. The stricter field check still found
52 correctly structured measures. Five of eight mixed posts retained
both kinds. None of three homemade links was complete. In a separate
controlled exercise with an explicit serving, two measures and a
single named batch, all 84 variants linked for review. Success on a
controlled layout does not predict success on an unfamiliar recipe.

Replaying the two earlier sets returned some useful detail in 100 of
100 and 83 of 84 relevant entries. One result qualified for automatic
saving and passed inspection. In a separate check of 360 ingredient
and amount layouts, 342 recovered every pair. No wrong pair was found.
These tests supply text, timestamps and example listings. They do not
test live access, speech transcription, image quality or place coverage.

### Separating recipes in build 52

When the caption describes a batch and the narration describes how to
serve it, the same measured list can appear twice. A later name alone
does not establish a second recipe. Compare the ingredients, amounts,
units, instruction order and preparation before offering a new card.
Keep an independent method, new dose or new ingredient available for
review. An appliance panel alone cannot supply the method for a second
preparation made from the same measures. A written list can keep its
own boundary with or without bullets.

The first iPhone check on build 51 surfaced an extra card. In a local
test of 90 fictional combinations the earlier reader offered two cards
60 times. The revised reader kept the one original recipe with its
three amounts and two steps in all 90. Separate controls check actual
second recipes with similar ingredients, uppercase cards and titles at
the end. These are regression checks with supplied text.

The signed development sources passed 732 iOS tests in 21 suites
and 31 companion checks. In a separate Simulator run all ten share
and recovery checks passed. Nine public links yielded suggestions.
The sender supplied only URLs. One cafe and one component survived
relaunch and repeat sharing in a guest library. The tour grew from
two suggestions to 16 in private review. No Mac reader was paired
or contacted. No temporary movie remained. The Simulator found
one method step in the component. A fresh speech-enabled iPhone
check is needed to verify the second step and the card count.

A first run with 48 previously unseen fictional posts used the same
scoring as [the earlier sets](#how-to-read-the-build-51-results).
Of 40 relevant posts, 30 had some useful detail. Independent review
judged 16 complete and 14 useful with corrections. Two more had clues
in the wrong fields and eight had no suggestion. One of eight
unrelated posts produced a drink for review. None was eligible to
save automatically.

The scoring script matched 21 of 30 names, three of four complete
tours, 18 of 24 drinks, 60 of 91 quantities with their units and
66 of 89 actions. Five of eight mixed posts had both kinds of result.
None of three homemade preparations was linked correctly. A stricter
review found only 52 of the 91 measures correctly structured. These
tests supplied text, timestamps and example listings. They cannot
establish live success rates, sound or image quality, or performance
across devices. No source examples are bundled with the reader.

### Reading the whole post in build 51

The private on-device route uses one flow for every supported URL.
There is no table of known posts, creators, venues or expected answers.

1. Read the link and related material from the share. Check the active
   library and any prior receipt. Follow a supported short link to
   the same platform. Verify the post and creator before reading its
   public details or following media addresses.
2. Check the caption, tagged place, image descriptions, cover, supplied
   text and available subtitle cues. Show useful details early. Some
   hosts expose only a subset. A city alone cannot identify a shop.
3. Check the images or scan the movie. Sample the opening and ending
   closely. Use small intermediate frames to prioritize visual changes
   while keeping coverage across the movie. Keep each sign with its
   time and each slide with its own text. Where possible, compare
   subtitle cues and on-device speech. Show how many images have
   been read and when the audio check begins.
4. Read drinks and places independently. Use nearby text, headings
   and repeated column alignment to associate names, amounts and steps.
   Keep separate preparations linked to their drink when supported.
   A correction, two different doses or a missing step can require
   review. Clear evidence that a mixture is for another use can remove
   an early drink suggestion.
5. Group place clues by stop, then check Apple Maps. A street can
   distinguish branches in the same city. A matching district can
   refine a broad clue. A different district stays visible for a
   decision. A roundup may grow and change order as the reader
   reaches more signs. A single post can suggest up to 24 stops
   and eight recipes.
6. Keep the sheet open or choose **Save when ready**. A provisional
   draft alone cannot file itself. On activation the owning app can
   finish the request using the same post identity, reconcile additions
   and send unresolved details to **Saved → To review**. Confirmed
   addresses and personal edits take priority. If a read stops after
   the preview, an unresolved address or recipe stays in review.
   A retry or a different link form for a recognized post can reopen
   the existing record when the owner and attribution agree.

For movies up to three minutes, the regular samples are at most a
second apart. Longer clips have wider gaps. The reader takes at most
182 regular samples and checks up to ten additional moments where
the picture changes. A new frame cannot displace a regular sample.
Repeated lettering alone cannot establish a business. A persistent
sign that also appears as a proper name nearby can support an exact
directory lookup in a known city. An explicit name without a city
can stay in review without a search around the reader.

The public reader limits combined text to 32 KiB and 384 evidence
blocks. It can miss a fast sign, difficult audio, an unfamiliar format
or a location hidden from a signed-out viewer. Reading pictures uses
visible text and available descriptions. It cannot infer a measured
amount from a pour or reliably name an unlabelled storefront. Keep
the original for verification. The [data flow](REAL_DATA_FLOW_STATUS.md)
describes temporary material and the account boundary.

#### How to read the build 51 results

The signed development sources passed 725 iOS tests across 21 suites
and 31 companion checks. In a separate Simulator run a sender supplied
one URL at a time through the iOS share sheet. All five new TikToks,
two Reels and two TikTok photo posts returned suggestions. No Mac
reader was paired or contacted. The checks found no temporary movies
left behind. These observations measure what came back from those
links at the time of testing. A second Simulator run confirmed a cafe
and a component in a guest library. Both survived relaunch. A repeated
share opened the existing record without creating another copy.

One long tour expanded from two early suggestions to 16 possible
stops after **Save when ready**. It stayed in **Saved → To review**.
Some names and addresses still needed attention. One photo post gave
four separate recipes. A Reel produced a six-ingredient component.
The Simulator found one instruction and a separate speech-enabled
check recovered a second. A matched listing and a correct ingredient
count alone cannot establish that a result is complete.

Nine generated movies exercised local recognition on macOS with the
same media reader. Seven offered a relevant suggestion and two
unrelated clips offered none when each result went through both
platforms' test routes. Recognition misheard a spoken action. The reader
flagged different doses in speech and on screen for review. A separate
test of 140 disagreements and 140 consistent controls found both amounts
in all 140 warnings and kept each disagreement out of automatic saves.

An isolated build 51 reader on the paired iPhone checked five public
TikTok links and two Reel links. All seven produced suggestions and
reopened the same private review record. First suggestions from the
five TikToks took 1.2 to 2.4 seconds in the reader. Finishing took
4.4 to 41.6 seconds including map checks. One video was only partly
read. Two neighborhood conflicts required a choice. A Reel produced
a correct six-ingredient component and an extra card named after a
spoken serving suggestion. The Simulator had missed the extra card.

The helper was removed. Development 0.5.3 (51) installed and launched
over build 50 after all 51 compared files matched. The separate app
was unchanged. The isolated reader does not test the two social apps'
own sharing interfaces, owner acceptance or physical feedback.

The tests change post contents independently of the URL. One test
keeps the same two links and creators while changing the name, town
and measurements. The only useful information moves among the caption,
on-device transcript, timed subtitles, frame text, description and
cover. With all six removed, neither a cafe nor a drink should appear.
The test uses local fixtures with artificial directory records.
It does not contact either platform.

Two independent sets tested the reader at different points in development.
Each first run used previously unseen synthetic posts. Replays below
used the same inputs and scoring after investigating failures. The sets
differ in difficulty. They exercise interpretation with supplied text
and a local directory, bypassing public access, pixel recognition,
audio recognition and live Maps coverage.

| Measure | First set, first run | First set, replay | Second set, first run | Second set, replay |
| --- | --- | --- | --- | --- |
| Relevant posts with some useful detail | 79/100 | 100/100 | 79/84 | 83/84 |
| Cafe names recovered | 53/77 | 74/77 | 53/60 | 56/60 |
| Tours with every name | 7/13 | 11/13 | 5/9 | 5/9 |
| Drinks identified | 52/62 | 62/62 | 45/48 | 46/48 |
| Correct amount and unit | 190/253 | 227/253 | 146/164 | 153/164 |
| Method actions retained | 138/184 | 161/184 | 116/133 | 121/133 |
| Correct batch links | 4/13 | 5/13 | 2/4 | 3/4 |
| Both kinds found in a mixed post | 15/20 | 19/20 | 11/12 | 11/12 |
| Unrelated posts with a suggestion | 4/20 | 0/20 | 0/12 | 0/12 |

Some useful detail means one correct cafe or a drink with two matching
ingredients, or a matching title and one ingredient. A partial tour can
pass that measure. An exact title, a complete method and the correct
branch each need their own check. A drink with incomplete measurements
can be reviewed without any numeric guesses.

Each first run found one questionable automatic save. The final replays
had one eligible post in the first set and none in the second. None of
those raised an automatic-save exception. These checks favor review.
They do not establish a general success rate or safety at scale.
One replay still suggested a preparation separately from the intended
drink. Full tours, nested batches, names and unmeasured narration remain
important checks before expanding access.

### City tags and cafe filters in build 50

The reported TikTok had a city tag. Its public description alone did
not yield a business. The timed captions named a shop and the opening
frames showed the name across two lines. The earlier reader returned
no cafe for the same link.

For a public TikTok or Reel whose own location identifies a city, town
or locality, the reader can now use that city to check one short cafe
name. It first preserves any stronger business tag, recipe or existing
group of places. An isolated name or an introduction in the same town
can come from the written caption, speech or a single image. The reader
keeps lines from different video frames separate. A timed introduction
can show a result while the movie is still being checked. The two stages
share the lookup. Only decoded frames count toward a video check.

For a city tag without a street, the Maps listing must have the same
name, a matching city in the address and a coffee category. A nearby
town or a street with the same name is insufficient. One exact listing
gets a confirmation button. Multiple matching branches need a choice.
**Save when ready** holds an unconfirmed location in **To review**.
The person can also skip the cafe or keep the original link.

For longer city-tagged clips the reader samples the opening seconds
more closely and still covers the rest of the movie within 24 frames.
When the full name appears in a frame, the sheet can show the time
alongside the Maps match. Timed text alone cannot create that marker.

After confirmation, the new import can surface under Recent activity
in Saved → Cafes. Favorites, Want to Try and All Cafes have independent
filters. Each sheet offers the choices that can narrow that category
and search. Pick multiple cities to include any of them. Choose a visit
or personal score range and combine it with details such as Imported or
Has a note. The result count changes in the sheet. Cancel or swipe down
to discard edits. Remove an applied choice or clear all to broaden
results without losing search text. A missing city is available as
**No city** where useful.

In an isolated Simulator library, a sender supplied just the reported
TikTok URL through the iOS share sheet. The reader found one named cafe
at the correct street in the tagged city. The video check identified
the name at 0:04. Confirmation added one cafe, visible through the city
and Imported filters. Skipping and including the cafe again worked.
A separate deferred check required an explicit location confirmation.
Relaunching the app retained one entry. Sharing the same link again
showed **Already saved**. A test starting with a link-only bookmark
replaced it with one confirmed result. The tests used no paired reader
or supplied caption. The sender is separate from the native TikTok app.
A successful test for this link does not predict success or timing for
other posts.

In a separate local check, each of two inputs worked with the tagged
city and public description. Reading only the first five seconds of
images found the same Maps listing as reading the timed captions
without decoding frames. The public description alone had yielded
no name. Neither check selected an address automatically.

All 303 focused tests passed across 19 suites. The cases include
conflicting shops, wrong towns, missing video frames and owner changes.
Six Saved UI scenarios covered filter drafts, offline search, cached
refresh, large text, Undo and failed saves. The keyboard check verifies
the entire query before and after submission and after clearing filters.
With the reader off, Debug refused four immediate and four deferred
checks. The signed development build and its three extensions passed
local signature and profile verification. A separate Simulator library
with 14 example cafes in 13 cities verified city search, combining
two cities and retaining both selections after the list collapsed.

On December 26, development 0.5.3 (50) installed over build 49.
All 51 files compared before the first launch were identical. The
separate app was unchanged. The first launch attempt was denied while
the phone was locked. Once unlocked, an isolated reader on the iPhone
matched the same single address in 1.51 seconds and finished checking
the video in 6.54 seconds in one run. These times start at the reader,
excluding the system share sheet. The test verified that a deferred
save required manual confirmation and a repeat lookup returned the
same record. It used a private test library without the app group.
The helper was removed and its absence verified. Mugshot Dev then
launched and the running build was checked. Native sharing from TikTok,
owner acceptance and distribution remain separate gates.

### Instagram locations and share feedback in build 49

The development reader uses only the location attached to the public
Reel whose identity and creator passed validation. A cafe name or
category can stand on its own. For an unclassified place with no
other findings, Apple Maps must return the same name as a coffee shop.
A name without a full address still needs a choice. A failed lookup
does not block video review. A location can be absent from the public
response even when visible on Instagram.

For the new Reel, Instagram supplied a city. The caption had a single
pin, then a line with the street, number and neighborhood. Mugshot can
combine these clues, check the named cafe against Maps and identify
the city tag separately from the written address. A second pin or an
unrelated stop cannot borrow that address. The person must accept the
listing before Mugshot puts it in Want to Try.

One video lasted barely longer than a whole second boundary. The
previous last sample could land past the last video frame. Sampling
now ends a quarter second before the end for clips longer than one
second, preserving the frame budget. Failed samples still count.

Mugsy uses the existing phone, map and camera poses during a check,
then reacts to the cafe, recipe or accepted request. Movement stops
at rest and under Reduce Motion. The share extension tracks its host's
activity separately from the app scene. Feedback accompanies the start,
first result, explicit choices and accepted writes. Review and deferred
requests have a softer cue. A failed write gets a warning. Background
processing, individual frames and repeated results stay quiet.

All 293 tests across 19 focused suites passed. Synthetic inputs include
a business tag without a caption or spoken name, an unclassified name,
a different street number, a private Reel, a failed lookup and an owner
change. A separate Debug check without the flag refused four direct
and four deferred requests.

The unpaired Simulator sent the new public Reel URL through the iOS
share sheet with no supplied text or media. It showed one cafe and a
matching Maps address before the video check finished. The sheet
reported **Video frames checked**. Confirmation, relaunch and repeat
sharing left one saved place. **Save when ready** left the address in
**To review** until confirmation. A screen recording verified the
moving eyes, blinking, posture, dots and short celebration. A Simulator
cannot establish how the feedback feels. The live Reel carried a city
tag. A business-only location on a live Reel remains a separate test.

Skipping the cafe prevented a save even after the video finished.
At the medium accessibility text size, the tester could scroll the
address into view, expand it and reach the confirmation button.
The prior tagged TikTok still showed one address. The untagged syrup
Reel yielded six measured ingredients and the written step. The
Simulator did not return speech for this run, so the additional spoken
step was absent. One confirmed component appeared in the test library.

A separate iPhone helper used 19 unchanged reader, Maps and inbox
source files, a disposable guest library and no app group. One URL-only
run returned the cafe name at 0.99 seconds, one Apple Maps address at
1.55 seconds and a frame check at 4.76 seconds. The helper verified
that an explicit choice was required, confirmed it in the test library
and found the same record on repeat. These times describe one read
after the reader started. They exclude opening the system share sheet.

The helper was removed and its absence verified. Development 0.5.3 (49)
replaced build 48 in place. All 55 compared files matched before launch.
The development process was verified running. The separate store app
remained on build 8. Native Instagram and TikTok acceptance, physical
haptic feedback, broader distribution and TestFlight remain separate.

### Tagged cafe review in build 48

The owner reported a video where two phrases from the narration became
two cafes. The creator's caption named the business with a spelling error.
The public post carried a coffee shop tag with a name and street address.
The earlier reader ignored that tag and took the text before a comma or
the word “in” as a business name.

The on-device reader now checks the public business category, name and
city after validating the post and creator. It stops a written place
at the end of the location and filters conversational phrases. A matching
neighborhood can support a small spelling correction. An unrelated tag
cannot replace a recipe, a different named cafe or a list of stops.
The tag may be absent from a public response even when the platform app
shows a location. A generic area or an unsupported category is insufficient.

Mugshot asks Apple Maps for the tagged business first. If there is no
matching result, a caption hashtag can support a second query using
words already in the business name. The single confirmation requires
one matching name, the street and number, and the city or district.
The name on Maps can differ from the title on TikTok. The sheet shows
both. Expand the card to choose another listing, search or skip.
**Confirm & save to Want to Try** records an explicit choice.
**Save when ready** leaves that choice for the person in **To review**.

If the person kept an earlier incomplete review made entirely of
unresolved commentary, sharing the same post can offer a fresh match.
The prior owner, post, revision and creation time are preserved.
The person can also open the older review and choose **Check again**.
The reader leaves choices, order tips, skipped stops, recipes and
completed receipts alone. Opening Saved alone cannot start a fresh read.

The original public link reproduced the two incorrect suggestions with
the previous reader. In the unpaired Simulator the URL alone yielded
one tagged name and a matching street address before video review
finished. Confirmation put one Maps listing in Want to Try. It survived
relaunch and re-sharing showed **Already saved**. A deferred check
remained in **To review** until explicit confirmation. Re-sharing with
a reconstructed earlier review recovered one listing in the same ticket.
**Check again** also recovered it from Saved. Skipping the suggestion
kept it out of the queue through the end of the video. The original
roundup, branch choice, latte and syrup checks still passed.

All 283 tests across 18 focused suites passed. A separate Debug check
without the reader flag declined four direct and four deferred requests.
On the owner's iPhone, a temporary test app used the same 19 reader,
lookup and inbox files with a disposable guest library and no app group.
One link-only run returned the tagged name at 2.5 seconds, a single
Maps match at 3.3 seconds and **Video checked** at 7.7 seconds. The test
confirmed the suggested address and found one matching review on repeat.
No test item entered the owner's library. These timings describe this
one read. The share sheet and saved-list checks ran in the Simulator.

The temporary app was removed and its absence verified. Development
0.5.3 (48) replaced build 47 in place. All 55 compared files matched
before launch, the separate app remained on build 8 and the development
process was verified running. Native TikTok acceptance, the physical
share matrix, distribution and TestFlight remain separate.

### TikTok recipe recovery in build 47

Four fresh shares failed on the owner's phone in build 46. The reader
checked two movies and missed the recipes. Two short links led to photo
posts, which the video reader rejected. A later attempt from Saved reached
the same unsupported format.

With the private reader enabled, the iPhone can check the public photo
list for that same post and creator. The reader fetches at most two
pictures together and recognizes text one slide at a time, in order.
Up to ten slides can be checked. It can join a continuation on the next
slide and keep distinct recipes separate. For an insufficient written
caption, an English timed text track offered with the movie can supplement
local transcription. A usable movie still requires decoded frames.

The following results used the four original links, an iOS Simulator
sender supplying one URL at a time, the system share sheet and Mugshot's
extension. The test library had no Mac pairing or preloaded results.

| Original symptom | Source | Result after review |
| --- | --- | --- |
| No clear match | A syrup described aloud, with its name on screen | One component with five ingredients and seven steps |
| Couldn’t open post | Eight pictures with instructions across slides | Four distinct syrup components |
| No clear match | Three recipes in a single caption | Three drinks and two linked preparations |
| Couldn’t open post | Seven pictures in drink order | One drink with six ingredients and seven steps |

The disposable library held four drinks and seven components with one
version each. A repeated share of the fourth link showed **Already saved**.
In a separate run a single selected syrup went to Components. Sharing
that link again offered only the other three. Both original TikTok
examples and the original Instagram Reel still reached decoded frames.
The new interpretations always need confirmation. Review uncertain text
and missing doses against the original. **Save when ready** can finish
the check in Mugshot and put those details in **To review**.

For a saved link, open **Saved → Shared posts → Saved links**, choose
**Check post**, then **Check again**. In two separate Simulator runs all
four empty bookmarks written with build 46 code moved to **To review**.
The original IDs, owners and links stayed the same. If the original was
never kept, share it again. No receipt was written to the owner's library
by these checks.
This verifies the examples and recovery path. Native source app acceptance
and the controlled share matrix remain separate.

All 277 tests in 18 focused suites passed. On the owner's iPhone a
temporary app used the same 17 reader and inbox source files, four public
links and a disposable local library. It had no shared app group. Both
movies reached **Video checked** and both photo sets reached **Photos
checked**. The recipe counts were one, four, three and one. The third
post also yielded two linked preparations. Each lookup found the same
receipt on repeat and none qualified for automatic saving. These were
direct iPhone reads. Share sheet and library screenshots came from the
Simulator. The temporary app was removed and its absence verified.

Development 0.5.3 (47) replaced build 46 in place. All 54 compared files
matched before launch, the other installed app remained on build 8 and
the development process was verified running. The check did not open or
change the owner's saved recipes. TestFlight and Release are unchanged.

### Branch review on iPhone

Development 0.5.3 (46) addresses the mismatch observed in build 45.
For a city-only roundup, Maps can return a single branch with a name such
as “Roaster on Hill” for a post that says “Roaster.” Opening the card or
reading a sign can trigger one regional check using the cafe name and the
first Maps location. Only valid local coffee venues with a matching base
name can be added. The check resolves up to three other suggestions.

The phone compares the two lines of a sign locally. A single matching
branch can show **Matches the sign** and lead the list on opening. If the
card is already open, new choices appear at the end. No address is selected
automatically. Editing, skipping or selecting a location stops a late result
from changing it. A failed lookup leaves the original choices and **Search
Maps** available. An older review can check for branches when expanded.
The original frame text is transient, so a repeat does not recreate a
sign label from the saved result.

The regression reproduced with only the wrong branch in the original
lookup. The revised check returned the branch seen at four seconds. All
265 tests in 17 focused suites passed. In a separate Simulator run, the
real extension left all four cafes unselected. Selecting only the matching
address added it to Want to Try. It survived relaunch. A repeat share showed
one saved cafe and three unresolved names. The guest library was restored.

On the physical iPhone, a local sender supplied one standard URL at a
time through the iOS share sheet. A temporary extension used the same
entry point and activation rules. Of 25 Swift files, 24 matched exactly.
Only the inbox was redirected to disposable guest storage. Both TikToks
and the Reel reached **Video checked** without a Mac reader. The address
list kept its order while open. Reopening showed the matching branch
first. The latte and mix queued together and the syrup included the
spoken finishing step. The temporary host and extension were removed.

The installed development app replaced build 45. All 54 checked files
matched before launch and the separate production app remained on build 8.
The owner's original cafe review offered all four branch choices in Saved
and in the installed extension. Existing recipe receipts remained visible.
No address was chosen in the owner's library. These tests used an iOS
test sender. They leave fresh shares directly from the TikTok and Instagram
apps, the wider device matrix and distribution approval open.

### Paired Mac test

This Debug experiment started with two TikToks and an Instagram Reel.
The operator can now choose between the original fixed list and a session
for public videos the owner shares. No post IDs, original media, creator
text or pairing files belong in the repository. This is separate from
the 24 required physical shares.

The trial used [SousVid's downloader](https://github.com/leshicodes/SousVid/blob/5d1d07813a966a914722d951a527a453b96a8c60/app/downloader.py)
and [frame sampler](https://github.com/leshicodes/SousVid/blob/5d1d07813a966a914722d951a527a453b96a8c60/app/frame_extractor.py)
and [Reel2Trip's local speech service](https://github.com/sonalidudhia/reel2trip/blob/3926ef80095c7efac552ab2bb99e1adcc59ee060/app/Services/WhisperTranscriber.php)
in an isolated checkout. Mugshot implements a small independent reader
using the same tools. It does not ship either project, import a logged-in
browser session or call the upstream services. This establishes a possible
route for authorized posts. Mio's acquisition method remains unknown.

1. Select one mode on the Mac. **Fixed list** accepts only a number from
   the verified list. A different short code requires a matching expansion
   from Apple's preview. **Public videos** starts with an empty list. An
   explicit share can send one encrypted, normalized URL. The reader
   validates the platform and video path. A short link must redirect
   directly to a video on the same platform. Older bookmarks and other
   accounts cannot start a read. A deferred read can resume only on the
   same pairing. The regular iOS preview remains available later.
2. For an eligible link with no usable details and no previous result,
   the sheet asks the Mac to check the post. The Mac contacts the platform
   and its media hosts using yt-dlp. The creator and ID must match before
   a caption can appear. A measured recipe can be confirmed immediately.
   **Save when ready** lets the person leave before the first result.
3. FFmpeg samples at most 36 frames from a movie up to 120 seconds and
   48 MiB. Apple Vision reads text while whisper.cpp transcribes English
   locally. The audio pass uses Reel2Trip's mono 16 kHz, 64 kbps MP3
   settings. A second pass tests the written recipe against the film.
   Explicit conflicting amounts need review. For a written batch ending
   in a cooling step, a spoken instruction can clarify what to add after
   cooling when the names, units and amounts match the ingredients.
   The measured recipe still needs confirmation. A short line next to an
   exact sign name can appear with its frame time. The sign is transient
   and cannot select a map address. Existing choices and edits stay intact.
4. On activation the owning app checks a deferred request again, waiting
   for media when possible. Partial readings, uncertain locations and
   reconstructed measurements remain reviewable. A completed private
   receipt, an outstanding review and a queued request are distinct.
   Two short codes that resolve to one post cannot duplicate a confirmed
   save. A failed movie can still yield a verified caption for review.
   If the reader cannot help, the existing preview and bookmark path remains.

Using an empty guest library, a local iOS test sender supplied only a URL
through the system share sheet. All three movies decoded with sound.
The two TikToks produced 16 and 36 sampled frames and the Reel produced 36.
The roundup returned four names. Two locations were confirmed and two
remained open. The other posts produced a drink and linked spice mix, and
a standalone syrup. The posts all contained useful captions. Screen text
and speech alone have not established reliable extraction. No paid model,
subscription, hosted worker or production data write was needed for this
test. This sender cannot establish the payload of a fresh native share.

#### Build 42 results

A test sender on iOS 27 supplied one URL per share, with no attached
caption or media. The Mac started with no cached results. Both times run
from the Mac's first request. They exclude opening the sheet, transfer
back to iOS and resolving locations. They are observations from one run.

| Post | Caption | Movie checked | Private library after relaunch |
| --- | ---: | ---: | --- |
| TikTok cafe roundup | 4.69 s | 9.51 s | Two chosen cafes saved, two locations in review |
| TikTok drink | 2.78 s | 10.45 s | One drink, eight ingredients, five steps and a linked four-ingredient batch |
| Instagram component | 1.16 s | 6.00 s | One six-ingredient syrup with two steps |

The frame at four seconds gave a location clue missing from the written
list. It differed from a Maps suggestion. Speech supplied the syrup's
second step after cooling. The drink test used **Save when ready**, then
confirmed both items in Saved. A repeat opened the existing receipt.

A separate test confirmed the component while only the caption was visible.
The app checks the rest of the video on activation before filing the confirmed
version. It can append a supported step for an unchanged batch. Changed
amounts go back to review. A failed connection preserves the confirmed
caption. An edit is always the person's own. A foreground callback now
waits for the current receipt before opening the inbox again. Reopening
an interrupted two-cafe save completed the outstanding item once.

Signed development build 0.5.3 (42) and all three extensions passed signing
and configuration checks. The in-place iPhone update from build 40 left all
53 files checked in this installation unchanged before launch. The production
app remained on build 8. The development app launched and its Mac pairing
was acknowledged. The automated TikTok test reached the share menu before
Apple reported canceled authentication. Separately, the paired iPhone
requested both TikToks. The Mac returned captions in 3.35 and 4.60 seconds
and finished the videos in 6.91 and 11.07 seconds from the start of each
read. The phone cache contained both sets of encrypted replies. A cache
entry cannot verify the sending app, visible result or library save.
The Reel had no device request in that first session. In a later session
the owner shared the Reel in Instagram. The caption arrived at 1.67 seconds
and the full video result at 7.31 seconds on the Mac. The owner confirmed
**Video checked**. Their iPhone showed six ingredients, the optional salt,
two steps and the private Components destination. **Confirm & save** was
still visible. This verifies review, leaving the final save open.

#### Public video test on builds 43 and 44

Build 43 launched over 42 on the development iPhone. All 54 files checked
before launch matched and the production app remained on build 8. The Mac
acknowledged a public video session with zero preloaded posts. The owner
shared a fourth post, a new TikTok. The Mac obtained its caption in
2.31 seconds and returned a video read after 8.69 seconds with 24 sampled
frames and local speech. The owner's screens showed **Video checked** and
then **Ready for Mugshot**. Neither screen proves a final library write.

The first draft incorrectly listed six pieces of narration and screen
text as ingredients and split the directions into thirteen steps.
The post had a long, flattened list and a numbered method. Build 44
recognizes this structure before processing individual text lines. It
keeps primary amounts, qualitative measures, optional toppings and ordered
instructions separate from approximate equivalents and promotional text.
A disagreement in measured amounts requires review. A complete caption
still needs explicit confirmation. Unsupported structures can be incomplete.

For an earlier import with no measured amounts and a visible interface
label in the ingredients, the active owner's local checked result can
offer **Review corrected recipe**. It requires the original source, creator
and title. A pending review stays unsaved until confirmed. A saved drink
opens a proposed version in the editor. Saving keeps the original and any
personal note. A changed recipe, expired pairing or missing reply cannot
trigger a fetch or automatic rewrite.

Development 0.5.3 (44) installed in place and launched on the paired
iPhone. All 54 checked files matched before launch. The production app
remained on build 8. Readback after launch found one matching drink with
the original six unmeasured items and thirteen steps. The checked reply
yielded nine ingredients and six steps. The physical edit is unconfirmed.

Independent URL-only shares in an empty Simulator library passed on build
44 with no preloaded posts, captions or media. Times run from the start
of each Mac read. They exclude share sheet launch and Apple file transfer.

| Post | Caption | Movie checked | Simulator result |
| --- | ---: | ---: | --- |
| TikTok roundup | 2.30 s | 7.26 s | Four names, two confirmed addresses, two left for review |
| TikTok drink and batch | 3.11 s | 12.74 s | One drink with its linked mix after deferred confirmation |
| Instagram component | 1.34 s | 7.22 s | One syrup with both steps after reopening the library |
| Newly shared TikTok drink | 2.17 s | 8.87 s | One drink with nine ingredients and six steps, verified in the library and on repeat |

The separate early confirmation test retained the spoken step. An
isolated fixture representing an older incorrect import accepted a
correction as a second version of one record and preserved the original
and its note. An offline unrelated-video control offered a bookmark.
All twelve Simulator flow cases passed. These observations do not
establish accuracy on other posts.

#### How much came from the video

In a separate offline check the test reader withheld the creator
caption and ran the original movie through FFmpeg, Vision and Whisper
again. The first pass missed the list and the drink and treated
unrelated text, including appliance controls, as ingredients. The paired
Mac now filters unlabelled screen text when there is no caption. It can
retain explicit place labels or measured recipe cards. For speech it
can isolate named stops and quantities from one named recipe. It converts
spoken numbers to digits and skips ambiguous amounts. These are selected
excerpts in the media evidence. They never become a creator caption.

| Original movie with caption withheld | Partial result in the Simulator share sheet |
| --- | --- |
| TikTok roundup | One named cafe with two possible locations. Three names missed. |
| TikTok drink | The drink title and two quantities. No directions or linked mix. |
| Instagram component | Six ingredients including optional salt. No directions. |

All three screens showed **Partial read**. No draft was automatically
filed. This measures the behavior of a limited English parser on the
same examples used to develop it. It does not establish accuracy on
unseen posts. The normal, caption-present path still returned the
original results on all three videos.

#### Running a bounded session

Use a private directory outside the checkout, Xcode, Python 3.11 or later,
FFmpeg, ffprobe, whisper-cli and an installed English-capable whisper.cpp
model. The development app must already have an active library. Use only
authorized sources. For fixed list mode, the private JSON file is an array
of one to 24 objects,
each with only `source` and `canonical` HTTPS strings. For TikTok use the
creator-qualified video URL as canonical. For Instagram use the creator-qualified
singular Reel URL. The test accepts neither captions nor media as inputs.

Set `PRIVATE` to a new private directory, `MODEL` to the model path and
`DEVICE` to the paired iPhone identifier. Use the active developer tools
matching the iPhone. Run this command from the app checkout.

```sh
umask 077
mkdir -p "$PRIVATE/home" "$PRIVATE/temp"
python3 -m venv "$PRIVATE/venv"
"$PRIVATE/venv/bin/python" -m pip install 'yt-dlp==2026.12.12'
xcrun --sdk macosx swiftc -O qa/social-share/ReadFrames.swift -o "$PRIVATE/vision"
python3 -B -m unittest discover -s qa/social-share
env -i PATH="$PATH" HOME="$PRIVATE/home" TMPDIR="$PRIVATE/temp" \
  DEVELOPER_DIR="${DEVELOPER_DIR:-$(xcode-select -p)}" \
  "$PRIVATE/venv/bin/python" -I -B -u qa/social-share/reader.py \
  --shared-videos --pair "$PRIVATE/session.pair" \
  --device "$DEVICE" --vision "$PRIVATE/vision" --model "$MODEL"
```

The public mode requires development build 43 or later. To use the
fixed list instead, substitute `--approved "$PRIVATE/approved.json"` for
`--shared-videos`. Fixed list support starts at build 42.

Keep the Mac session open. In a second terminal with the same private
directory and an unlocked paired iPhone, run the following command.
It restarts only the development app.

```sh
python3 -B qa/social-share/pair_device.py --device "$DEVICE" --pair "$PRIVATE/session.pair"
```

The helper verifies a one-use file in the development app cache.
The launch argument is a random handle. Only the app can bind the
pairing to its active owner. If launch fails after staging, retry with
the printed resume option during that session. The helper verifies the
staged file before retrying. Wait for **Mugshot connected** on the Mac.
The app's acknowledgment establishes the connection only.

For a disposable Simulator library, replace `--device "$DEVICE"` in the
reader command with `--simulator "$SIMULATOR_ID"`. Copy the pairing file
to the Simulator app's `Library/Caches/MugshotReader-<UUID>.pair` and
launch with `--connect-social-reader=<UUID>` using the same uppercase UUID.

Apple developer tools check a session-specific App Group cache.
Public video requests carry a sealed URL. Fixed list requests carry
an approved index. Replies are encrypted. No incoming server, phone
network permission or firewall change is needed. The private
[data flow](REAL_DATA_FLOW_STATUS.md) explains the handoff.
Both modes require a paired Mac.

The fixed list reader stops after delivering every approved result.
Public video mode waits for new shares. Both modes stop on Control-C
or after six hours. Temporary job files are removed on success or handled
failure. After an abrupt kill inspect the private temp directory for
residual media. The phone can reuse a checked result only for the session.
Treat pairing files as secrets. There is no automatic restart.

### Access options without a new subscription

[Mio's guide](https://mio.travel/lounge/how-does-mio-travel-find-places-in-a-video)
describes returning existing places on repeat shares and finishing new reads
later. Its [folder guide](https://mio.travel/lounge/how-does-mio-travel-import-saved-folders)
describes sending post links from the Instagram export flow. Its
[privacy notice](https://mio.travel/privacy) mentions extraction providers.
These sources do not identify the video acquisition method or authorize
Mugshot to use the same route.

An authorized first-party option to investigate for a subset of Instagram
creators is [Business Discovery](https://developers.facebook.com/documentation/instagram-platform/instagram-graph-api/reference/ig-user/business_discovery).
It requires the username of a professional account and qualifying access.
Licensed audio, copyright restrictions or disabled Reel downloads can
suppress the video URL for another creator's media. Verify the app's reviewed use,
exact post identity, processing rights and deletion path before any trial.
The TikTok owner check above rules out a general link reader via Query Videos.
The [US terms](https://t.tiktok.com/legal/page/us/terms-of-service/en)
require written approval for automated extraction. The presence of a
third-party API or a retrievable media URL does not establish permission.
An independently authorized creator catalog could match canonical post
IDs to supplied originals. It would cover only participating creators.
Neither route is configured. Verify any third-party use against
[Apple's review guidelines](https://developer.apple.com/app-store/review/guidelines/#intellectual-property)
before release.

### Provider review

No entry below has an approved grant for either platform. No post, API key,
test payment or customer request was sent to any candidate. Technical
documentation and availability of an API do not establish Mugshot's rights.

| Candidate | TikTok | Instagram | Evidence still required |
| --- | --- | --- | --- |
| ShortVid API | Hold | Hold | [Single-post pricing](https://shortvidapi.com/pricing) differs from feed pricing. Its [terms](https://shortvidapi.com/terms) leave platform compliance with the customer. Review [request logging and retrieval partners](https://shortvidapi.com/privacy) before sending any link. |
| ScrapeCreators | Hold | Hold | [Prepaid detail requests](https://scrapecreators.com/pricing) can return metadata and temporary addresses. Hosted media is a separate cost and retention decision. [Terms](https://scrapecreators.com/terms) leave third-party compliance with the customer. |
| Importly | Hold | Hold | [File delivery](https://www.importly.io/pricing) is priced by size. Its [terms](https://www.importly.io/terms-of-service) require the caller to have rights. Verify source permission and retention before any transfer. |
| Supadata | Hold | Hold | [Extract](https://docs.supadata.ai/get-extract) and metadata coverage, including full captions and slides. [Terms, section 5](https://supadata.ai/legal/terms) assign compliance responsibilities to the customer. Scope of platform permission and [data handling](https://supadata.ai/legal/dpa) need review. |
| mamitsu | Hold | Hold | Check coverage of TikTok photo posts, carousels and evidence references. The [service terms](https://usemamitsu.com/terms) alone do not establish permission for this use. |
| ClipParse | Hold | Hold | [Terms](https://clipparse.com/terms) grant no rights to the posts. Confirm rights, silent text, multi-drink handling and processor dependencies before considering a recipe pilot. |
| Licensed originals or partner catalog | Hold | Hold | Obtain creator or partner permission for exact links and media, machine reading, attribution, private saving, revocation and retention. Report catalog matches separately from unfamiliar links. |

For each proposed source and territory, verify automated access to another
creator's post, caption and slide coverage, speech and frame analysis, derived
facts, image display and storage, attribution, sub-processors, model training,
log retention, deletion and revocation. Record which formats are excluded.
A cost and retry limit, first-use consent with a local option, a revocable
owner-scoped submission credential, and an independently tested private
worker must precede any externally processed post. Keep provider secrets off
phones. Do not request a social password, scrape, or reuse the viewer's session.

## Run the device check

Use a signed development build with the expected account, app group and
working sign-in configuration. Open **Settings → Developer → Share check**
and start the 30-minute check. The equivalent development launch argument
is `--check-social-shares`. A new session clears the preceding report.

1. Record the build, iOS version and native app versions separately from
   any source material. Use two fresh creator-authorized examples of each
   row per platform. Maintain a separate permission register with opaque
   case numbers. The check never stores a post ID, so it cannot prove
   uniqueness on its own.
2. Share directly from the social app to Mugshot. Compare the caption
   visible in the app with the text shown inside the temporary check. Mark
   source app, case, caption view and completeness. Tap **Record check**.
   Cancel leaves no observation. If Mugshot is missing from the share sheet,
   record the failure in the pilot log as an attempted but unsupported case.
3. Repeat six known links for the same owner, including expanded and
   collapsed captions. Mark those as repeats. A pasted link, a supplied
   original and a simulator session belong in separate controls.
4. **Finish and resume normal sharing** stops interception and retains the
   temporary counts. **Clear checks** or `--end-share-check` erases the
   session. The next launch after 24 hours clears old files. iOS may evict
   caches sooner. Never copy the app container for this report.
5. For an authorized diagnostic readback, copy only the active check's
   observation subfolder under the app group's
   `Library/Caches/ShareCheck-development-v1`. Run
   `python3 -B qa/social-share/report.py <session-folder>`. The parser
   rejects unexpected fields. Review the totals against independent case
   numbers, including attempts where the extension could not open. The
   caption comparison for repeats is separate from the first-share table.
   Pasted links and supplied media have their own control counts.

| Case | TikTok target | Instagram target | Verify |
| --- | --- | --- | --- |
| Single cafe | 2 | 2 | Stable place, correct city, matching recommendation |
| Cafe roundup | 2 | 2 | Eligible places, duplicate mentions, branches and per-place tips |
| Caption recipe | 2 | 2 | Full caption, quantities, batch and preparation |
| Spoken recipe | 2 | 2 | Whether audio is actually accessible and the instructions can be recovered |
| Silent text | 2 | 2 | Whether multiple distinct frames can be read |
| Photo sequence | 2 | 2 | Original order, readable slides and no dropped drink |

**Stop for a format** when the app only supplies links and the source has no
approved reader. A single success does not clear the rest. Establish one new
cafe and one recipe per platform end to end before the wider pilot. Confirm
a preview, private durable write, relaunch and sync separately.

## Ownership and operational limits

- The new route is compiled for Debug. Existing Home library and share
  switches guard entry. Distribution activation rules remain unchanged.
  Debug offers one web link, text, up to ten images and one video.
- Each owner has a protected directory inside the development app group.
  Use a cross-process lock, revision checks, a seven-day review deadline
  and separate private link retention. Up to 64 unfinished entries are kept.
  A new login cannot claim another owner's pending work. Guest imports stay
  in the guest area. Owner export includes the private records, never the
  temporary media file. An account that never shared a post exports an
  empty list. Existing records require matching ownership and are read
  without queue maintenance. Owner deletion clears the whole owner folder.
- An attached movie requires explicit consent to stage. The maximum is
  48 MiB and 120 seconds. The app samples up to 45 frames, including the end
  of a long clip. The optional service still accepts only positions 0 to
  90. External media
  references are disabled. Slide providers share an eight-second delivery
  deadline. Missing or excess files mark the input incomplete. The local
  reader routes machine-read amounts to review. A separate cafe slide does
  not hold up a complete written recipe. The movie is cleared on completion, removal or
  the next queue sweep after 24 hours. There is no guaranteed background
  cleanup while iOS keeps the app suspended. No model is downloaded.
- Raw input text is stripped from saved social requests after extraction.
  Selected ingredients, steps, credit, place details, tips and source links
  are private content. The protected receipt can retain short names of
  saved items and their components until the owner deletes the history.
  It stores no duplicate recipe body. No new analytics event contains these fields.
  The diagnostic instead records coarse types, counts, size bands and
  tester choices. It runs before map lookup, media reading or library writes.
- A cafe retry uses the existing verified place identity and writes only
  the owner's Want to Try membership. A private recipe uses the existing
  workspace writer. The optional analysis budget has no library write path.
  The [Home compatibility gate](SUPABASE_RELEASE_WORKFLOW.md) still applies.

## Optional visual analysis

For shared URLs see [build 71](#private-imports-in-build-71). The
following per-post option covers attached movies only.

The development build defaults to local reading. The separate
[server pilot](SUPABASE_RELEASE_WORKFLOW.md) is undeployed and off. A
per-post switch in an explicitly enabled build applies only to an attached
movie from an eligible signed-in owner. It never applies to guests,
bookmarks, link previews or a later share. There is no upload picker.

The device recognizes text and, when available, speech. With explicit
permission it takes at most one representative image per quarter of the
movie. The request permits at most 24 evidence entries, 8,192 UTF-8 text
bytes and four fresh JPEGs of at most 768 pixels on the long side and
192 KiB each. No original movie, audio file, social session, post URL,
device file path or Maps choice is a request field. Frames and excerpts
can contain personal details. The app removes common links and handles
from text. The function strips image metadata and sends no owner or job
identifier to the model. The server uses `store: false`. Review
[OpenAI data controls](https://developers.openai.com/api/docs/guides/your-data)
before activation. This option does not promise zero provider retention.

An unavailable service leaves the local reader usable. An analyzed recipe
requires review if the source is incomplete, a quantity or step lacks
matching evidence, or the local reading conflicts. No model response can
choose a Maps ID, change an existing favorite or publish a post. A source
link, reviewed draft and receipt stay in the existing owner boundary.

### Synthetic cost check on December 22

Three live calls used generated content only. The last example used four
clear slides, synthetic narration, offline Apple recognition on a Mac and
four 533 × 768 frames. Luna recovered both stops, the tool from speech,
the 15 ml serving, the 30 ml variation and the separate spice mix. An
offline replay of this response through the function and app readers
produced two cafe suggestions and one drink with its linked mix. No
location was verified and the recipe still needed review. Nothing was
automatically filed in that replay.

| Input | Total input tokens | 30-minute writes included | Output tokens | Calculated USD |
| --- | ---: | ---: | ---: | ---: |
| One cafe image | 2,327 | 2,324 | 87 | 0.000334300 |
| Drink and component images | 4,111 | 4,108 | 249 | 0.000638300 |
| One minute, four frames and excerpts | 2,996 | 2,993 | 345 | 0.000546925 |

The total was $0.001519525 at [standard GPT-6 Luna prices](https://developers.openai.com/api/docs/pricing).
Each call used three regular input tokens and zero cache reads. The
calculation uses $0.10 per million regular input tokens, $0.125 per million
30-minute writes and $0.50 per million output tokens. The project key could
not verify the posted credit deduction. Token counts will vary. This
measures extraction after access and excludes retries and infrastructure.

## Verification before distribution

Use the [Home preview checks](HOME_RECIPES_IMPLEMENTATION.md), focused
`SocialShareTests`, `SocialEvidenceTests`, `SocialQueueTests`,
`SocialVisualEvidenceTests`, `SocialPreviewTests`, `SocialReadingTests`,
`SocialAnalysisTests`, `SocialDeliveryTests`, `SocialCenterTests`,
`SocialPostReaderTests`, `SocialDeviceReaderTests`, `SocialPostImportUITests` and
`python3 -B -m unittest discover -s qa/social-share`. Simulator checks with a
local test app exercised the system share sheet, a bookmark upgraded
with a caption, two linked components, a two-slide drink, a silent movie,
unverified locations and existing Maps routing. A mixed example returned
a real Apple Maps candidate for a sample name. Selecting its address put
the cafe in Want to Try with its own tip and the drink in Recipes. Both
reopened after relaunch. A written gingerbread example kept the quarter
teaspoon serving, separate spice batch and two alternatives. Tests for
exact matches, automatic filing and sync used controlled services.

The expanded run on December 22 passed 187 tests across 14 suites, including
account export and Saved regressions. Five report tests also passed.
Six isolated function tests covered the disabled path, authorization,
input validation, reservation and response handling. The service was
simulated in those tests. Development builds 34 and 35 launched in place
on the paired iPhone. Existing development files matched before launch
and the main tabs appeared. The separate production installation did not
change.

The build 36 pass covered 206 tests across 14 Simulator suites, three
app UI tests and four controlled share tests. The signed development app
and its three extensions passed the signing and configuration checks.
Development 0.5.3 (36) from `c3c4f1b8420c57998f12be8d4c508fad38de8251`
replaced build 35 in place. All 54 compared development files matched
before first launch. The foreground process and five main tabs were
verified. Production stayed on 0.5.3 (8). The caption exercise used a
separate Simulator library.

The later isolated [iPhone checks](#iphone-share-checks) established local
English speech on one phone with a generated clip. The native share matrix,
real-post speech accuracy, hosted sync, manual VoiceOver, physical acceptance
and TestFlight remain open.

Use a separate held-out set of 50 cases per platform and category, plus
20 mixed and 20 negative cases. Count unsupported shares. Report useful
previews, corrections, exact branch precision, cafe recall, ingredient and
unit accuracy, batch links, method coverage, private receipts, sync and
cost separately. Measure cold and repeat times to visible response, safe
dismissal, usable preview and receipt. No public enablement or unattended
production saving follows from these development tests.
