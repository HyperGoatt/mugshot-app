---
document_type: living
status: current
last_verified: 2026-12-22
---

# Saving a cafe or recipe from a social post

**Development only. The access pilot is open.** No real TikTok or Instagram
shares have been counted. No approved source agreement or authorized pilot
corpus was available for this check. A shared link, an offered preview and
readable media are three different things. Simulator results describe only
Mugshot's behavior for the specified inputs. Do not use them for platform
coverage, accuracy, latency or vendor selection.

## What works in the development app

1. From the iOS share sheet choose Mugshot. Alternatively use **Saved → Import**
   or **Recipes → + → Import a post**. A known guest or signed-in account must
   already be active. TikTok and Instagram post links are recognized locally.
   A link without usable information can be kept in **Saved links**. No provider
   receives it. A later share with a useful caption can replace this bookmark.
2. The sheet separates cafes from drinks. Distinct addresses need a matching
   city and local clue before a single exact coffee venue is preselected.
   Review other branches by name and address, change a match or skip it.
   Map lookup sends place clues to Apple. It does not send the post link.
   A recommendation stays with its cafe and apart from the personal note.
3. Check amounts, adjust instructions and include or skip the homemade parts.
   One confirmation covers the checked results. A shared syrup links to one
   exact recipe version, with a separate dose on each drink. A source image
   is never downloaded from a social site. Use the existing Mugshot artwork
   when no usable cover has been supplied.
4. **Save when ready** records an explicit choice for this one post during
   a slow map search or for an attached movie. The extension closes only
   after the request is on disk. Work resumes in the owning app on activation.
   There is no server worker running while Mugshot is closed. Clear private
   results can be filed then. A partial read, disputed amount or uncertain
   branch stays under **Saved → To review**. A reviewed parent and its parts
   enter Recipes together. A cafe enters Want to Try. The sheet's **Ready for
   Mugshot** confirms the handoff. A completed item has a library receipt.
5. Reopen the original from Shared posts, the saved recipe or a cafe with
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

| Source | Measured native cases | Permitted path established here | Decision |
| --- | --- | --- | --- |
| TikTok | 0 of 12 | Examine a post that a tester is allowed to supply. [Query Videos](https://developers.tiktok.com/docs/en/tiktok-api-v2-video-query) checks ownership against the authorized TikTok account. [Embed](https://developers.tiktok.com/doc/embed-videos/) is a display feature. | No live reader for arbitrary creator links. Measure direct shares, including short links, slides and missing captions. |
| Instagram | 0 of 12 | Test authorized direct shares. [Instagram oEmbed](https://developers.facebook.com/documentation/instagram-platform/oembed) limits the returned content and derivatives to embedding. [Instagram terms](https://srt.facebook.com/help/instagram/581066165581870) address permission for automated collection. | Keep oEmbed out of extraction. Measure Reels, carousels and single images separately. |
| Supplied originals | Separate controls only | A tester supplies a file they have permission to process. [Apple SpeechAnalyzer](https://developer.apple.com/videos/play/wwdc2025/277/) is used only with an installed English model on a supported device. | Test screen text and speech separately. A file cannot prove a link-only route. |

### Provider review

No entry below has an approved grant for either platform. No post, API key,
test payment or customer request was sent to any candidate. Technical
documentation and availability of an API do not establish Mugshot's rights.

| Candidate | TikTok | Instagram | Evidence still required |
| --- | --- | --- | --- |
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
  48 MiB and 90 seconds. The app samples up to 45 frames. External media
  references are disabled. Slide providers share an eight-second delivery
  deadline. Missing or excess files mark the input incomplete. An amount
  read from a slide or video needs review. A separate cafe slide does
  not hold up a complete written recipe. The movie is cleared on completion, removal or
  the next queue sweep after 24 hours. There is no guaranteed background
  cleanup while iOS keeps the app suspended. No model is downloaded.
- Raw input text is stripped from saved social requests after extraction.
  Selected ingredients, steps, credit, place details, tips and source links
  are private content. No new analytics event contains these fields.
  The diagnostic instead records coarse types, counts, size bands and
  tester choices. It runs before map lookup, media reading or library writes.
- A cafe retry uses the existing verified place identity and writes only
  the owner's Want to Try membership. A private recipe uses the existing
  workspace writer. No new server schema, hosted job or deployment.
  The [Home compatibility gate](SUPABASE_RELEASE_WORKFLOW.md) still applies.

## Verification before distribution

Use the [Home preview checks](HOME_RECIPES_IMPLEMENTATION.md), focused
`SocialShareTests`, `SocialEvidenceTests`, `SocialQueueTests`,
`SocialDeliveryTests`, `SocialCenterTests`, `SocialPostImportUITests` and
`python3 -B -m unittest discover -s qa/social-share`. Simulator checks with a
local test app exercised the system share sheet, a bookmark upgraded
with a caption, two linked components, a two-slide drink, a silent movie,
unverified locations and existing Maps routing. A mixed example returned
a real Apple Maps candidate for a sample name. Selecting its address put
the cafe in Want to Try with its own tip and the drink in Recipes. Both
reopened after relaunch. A written gingerbread example kept the quarter
teaspoon serving, separate spice batch and two alternatives. Tests for
exact matches, automatic filing and sync used controlled services.

The focused run on December 22 passed 166 tests across 10 suites, including
account export and Saved regressions. Five report tests also passed.
These checks do not establish the native share matrix, speech model on
the owner's device, hosted sync, manual VoiceOver, physical acceptance
or TestFlight.

Use a separate held-out set of 50 cases per platform and category, plus
20 mixed and 20 negative cases. Count unsupported shares. Report useful
previews, corrections, exact branch precision, cafe recall, ingredient and
unit accuracy, batch links, method coverage, private receipts, sync and
cost separately. Measure cold and repeat times to visible response, safe
dismissal, usable preview and receipt. No public enablement or unattended
production saving follows from these development tests.
