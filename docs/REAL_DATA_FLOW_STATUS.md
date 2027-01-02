---
document_type: living
status: current
last_verified: 2027-01-01
---

## Saved recipes and Home — 2027-01-01 development preview

The owner workspace keeps optional collection membership, favorite IDs, Next up, private component history and method preferences. A cup references an exact recipe version and can select an exact ingredient batch. Saving a new matching sip clears Next up once. Retrying the same sip does not consume a later selection. A finished batch is immutable and never creates a visit, sip, rating, publication or inventory event. Batch images follow private Home media reference tracking. Existing guest adoption and reconciliation keep owner boundaries.

The Home composer keeps recipe preparation and timers in its private draft. For an explicitly approved recipe it writes a separate private, immutable copy of just the displayed directions. Draft and audience identify the approval. The post worker can attach this copy after finalization via the existing recipe permissions RPC. Review changes invalidate stale grants. A failed access check leaves the copy private. Post visibility alone grants no recipe access. The app does not send equipment, linked formulas, batch identifiers, next-time reminders, personal monitors or source thumbnails in those directions.

### Private recipe and cafe covers

Development social imports can show a temporary poster for a completed single-subject save. The app checks the active account, receipt and original post or exact Maps branch. A standalone homemade ingredient must be the sole subject and have its own save. A drink’s linked ingredients never inherit its cover. Link-only, incomplete, excluded and ambiguous saves stay out. The app can check an eligible original preview through Link Presentation on opening the item again. Older saves require a manual check first. There is no new paid or backend service.

The app ranks available post stills and sampled frames on device. Faces, dense text, packaging, low quality and weak subject matches can leave a cover empty. Previews are memory-only for up to three minutes and clear on backgrounding, account change or memory pressure. They never become post photos, synced media, branded shares or public cafe images. A temporary preference can expire. Original library photos and owner choices take priority. Chosen recipe photos use existing private Home media. Chosen cafe photos, draft photos, local hide choices and eligible receipt IDs stay in the protected account directory on this device.

The [library writer](HOME_RECIPES_IMPLEMENTATION.md#storage-and-rollout-boundaries) and [mixed-version protection](SUPABASE_RELEASE_WORKFLOW.md#home-recipe-activity-compatibility) are candidates only. A new library write carries a private collection marker so older clients cannot clear unrecognized fields by omission. No production migration or rollout is included.

## Cafe Details — 2027-01-01

### Which places appear on Map

On the main Map, **All** asks Apple for cafe points of interest and for
coffee shops in the visible region. Selecting All clears typed search
text and refreshes the area. An active text search, a different filter
or the map opened from Saved suspends this area lookup. Broad regions
show a zoom prompt. The app waits for the camera to settle, limits request
frequency and discards outdated responses. An incomplete search can
still show results and offer a retry.

The app keeps area results in memory and merges them with existing
pins. Matching known places retain their visit identity and ratings.
An unrated discovery uses a mint pin. Panning and showing these pins
do not write a cafe, create a visit or send a Google request. Neither
Google nor the Overture index supplies the area pins. Apple search
results can omit businesses.

### How the app selects a listing

For a signed-in viewer, full Cafe Details can send the catalog UUID or
Apple ID, or both, to Mugshot. A verified response supplies the Google
ID. A successful null response can mean the viewer already reported
the listing. It suppresses automatic matches, including stored choices
and the reviewed Debug snapshot. A network, account or permission error
prevents automatic fallback. Manual search remains available. A local
rejection hides the same ID even if the server later returns it.
A legacy Google ID alone cannot authorize inline details. Changing the
viewer or storefront resets the active card, search and submission.

When signed out or when the review function is undeployed, the
[development pilot](LOCAL_CONFIG_SETUP.md) checks the viewer’s local
choice or rejection, then the reviewed snapshot. With neither available,
it looks for an independent query in the curated directory first. If
that has no query, Debug can check the bundled Overture Places index.

The read-only index contains public business names, street addresses,
cities, regions, countries, storefront coordinates and license notices.
It has no Google IDs or user data. The app checks candidates within
180 meters of the storefront on the device. A normalized business name,
numbered street and city must agree, as must the state when supplied.
The name comparison tolerates certain omitted category suffixes.
A source may supply a missing suite if the remaining evidence selects
one unique branch. A conflicting suite prevents a match.
Only one distinct query may survive. Missing or ambiguous candidates
leave the picker available. The app makes no request to Overture.

Opening full details can send the independent business name and address
to Google Text Search. Raw Apple Maps fields, coordinates, personal pins,
account IDs, friends, notes and journal entries stay out of that request.
The compact map preview skips it.

Concurrent requests for the same text share one lookup. The app uses
an ephemeral session without cookies, redirects or a URL cache. It
requests up to two IDs and a next-page token. Exactly one usable ID
and no next-page token permit a likely match in Places UI Kit Essentials.
Missing or ambiguous results leave manual search available. The app
checks that the SDK returned the requested ID. This check cannot prove
that the ID belongs to the right storefront.

### What a choice or report changes

**Find on Google** sends the typed query to the Place Search component
when the viewer submits it. In the development pilot, the device can
reuse an ID for that viewer and storefront. Automatic choices expire
after 30 days. Manual picks and hidden IDs have no expiry. Signed-out
viewers share one guest profile on the device. Flagging an incorrect pilot
listing keeps it hidden across openings. The viewer can undo the most
recent local flag from the picker before leaving that detail, or pick a
different location. These flags and proposed corrections stay on the
device. They never approve a shared link or reassign visits.

Reporting a server-verified link uses the account-bound review function
when available. After a successful server lookup, manual choices stay
on screen only unless the viewer submits a suggestion for review.
Shared review receives provider or catalog IDs under the
active account. A tap on the external listing link can send the cafe
name and address plus the current eligible place ID to Google Maps.

The matched Essentials component shows Google attribution, photos and
opening status where available. It requests the address and opening
hours in Overview and reviews in a separate tab. Switching tabs does
not issue a new Text Search. Google content
stays outside Mugshot storage, analytics, the Apple map and the cafe score.
The [private review tables](SUPABASE_RELEASE_WORKFLOW.md) store identifiers,
decisions, timestamps and submitting account references. They never store
Google response text, photos, phones or coordinates. A failed component
leaves native content and retry available. [Debug configuration](LOCAL_CONFIG_SETUP.md)
includes a live check that logs whether search returned a single candidate
and whether the SDK returned the requested ID. It logs neither ID.

### Activity and cafe score

For an authenticated viewer, the app queries equivalent storefronts
through the existing catalog access policies. Personal history deduplicates
local and remote sip IDs. Up to 200 recent visible sips populate the
activity sections. Confirmed friends are paged separately. Other people’s
friends-only rows never enter the public group.

The independent cafe score pages through all eligible shared posts
using the viewer’s session. It counts standalone or primary cafe visits
once. The caller-filtered V2 projection supplies the cafe score. An
explicitly hidden or absent score contributes nothing. For an older
session without a reflection, only an authorized matching public Cafe
Pulse rating can contribute. The app drops incomplete results and
discards responses on viewer or cafe changes. The score is never saved
as a personal rating. No new server contract is required.

## Friends Feed, independent ratings and Journal search — 2026-12-31

The [linked order store](../testMugshot/Services/Supabase/LinkedOrderStore.swift)
requests only identifiers authorized for the viewer. Friends selects the
first matching post in feed order after search. Other scopes and Journal
keep individual posts. Activity resolves the sender's post through the usual
detail read. Post creation saves link intent with the pending visit. Recovery
uses the same finalized post and invitation or send operation on retry.

The [new contracts](LINKED_ORDERS.md) return sip and optional cafe scores
in the V2 Feed projection. A missing cafe score stays absent. Older servers
use the existing V1 projection and on-screen rating request when the new
function is unavailable. Detail still uses the audience-filtered reflection.
A requested visibility change requires the new write contract. Both
migrations are deployed. Signed-in tests on disposable QA passed.
Multi-account testing on real devices remains open.

Activity → Shared reads visit recommendations for the current sender
or recipient. It uses the authenticated viewer's session to resolve
post titles, handles and detail. A note belongs to the share. Sending a
post never copies the author's photo or journal into a message, grants
access to the post or changes its audience. A missing or inaccessible
post can become unavailable. No shared post content is persisted by the
inbox. On an uncertain send, check Sent before trying again.

Journal uses the owner policy on `visit_v3_reflections` and filters on
both the signed-in user and the loaded visit IDs in groups of at most 100.
It joins the optional context rating and note search fields only to the
matching owner and visit. A failed enrichment leaves ordinary visits
available. Note text stays out of shared summaries, search result cards
and Feed.

## Private imports in Debug — 2026-12-31

The [build 71 reader](SOCIAL_IMPORT_PILOT.md#private-imports-in-build-71)
writes a protected owner request before network work. The share sheet
can refine that request by revision. A repeat can read the prior receipt.
Only the owning app writes library items. A user correction, deletion,
owner change or expired request prevents a stale result from filing.
The local receipt keeps categorical sources and saved item identities.

The device is the default. With enhanced imports enabled for a signed-in
account, the app stores a versioned choice in the owner inbox. Only new
requests with that version can stage a separate, protected, backup-excluded
file. The model input contains selected public evidence and can include
personal information visible in text and images. It excludes source URLs,
login credentials, the movie, raw audio and the Apple Maps identity.
Account export excludes the temporary file and job authorization. The
first access after 24 hours rejects expired evidence and a writable scan
cleans it up. Completion, Undo and revocation remove it sooner.

The paid job uses a stable, owner-specific UUID derived from the verified
destination and creator. Two devices resolving the same post reuse the
same charge key. An evidence mismatch prevents reuse of an unrelated result.
On build 71 the extension has no server credential. The containing app checks the
active user, version and revision again before a file-backed transfer to
read-social-post. The [worker](SUPABASE_RELEASE_WORKFLOW.md) receives an
opaque queue handle, claims evidence and reserves one model call. OpenAI
receives no owner or job key. The app validates evidence references, commits
the revised ticket, then acknowledges the temporary result. Switching to
device only invalidates local consent first and retries server revocation on
activation if offline. A request already dispatched cannot be recalled.
The [hosted pilot](SUPABASE_RELEASE_WORKFLOW.md#private-social-import-pilot)
is active for a single account with no count or expiration. The iPhone
and server both confirmed opt-in. Both import paths share the same
$10 monthly ledger. A new UTC month renews the budget and keeps the
existing job IDs for duplicate detection. The worker processed synthetic evidence
submitted directly to the queue. Two real build 71 checks subsequently
produced a private cafe and component after owner review.

Build 72 uses [share sheet access](SUPABASE_RELEASE_WORKFLOW.md#share-sheet-access).
The private endpoint is active. It issued the signed-in app a 24-hour
import pass for its existing opt-in. Issuance creates no job or charge.
Only this pass and its project and consent binding go in the shared,
device-only, unlocked Keychain. The account session and model key stay out
of the extension. The sheet can submit selected evidence and poll while
open. The owner, revision and consent are checked before delivery and again
on response. Acknowledgement follows the protected ticket write. Dismissal,
timeout or absent access leaves the same job available to the app. A
confirmed selection freezes the displayed destinations and amounts against
late suggestions. Only the app commits library records and announces the
result locally. No new analytics, raw-media uploads or tables are involved.

In development build 74, a single named coffee business read from a
cited frame or slide can trigger a Maps lookup if the post independently
supports the town. An exact city and region hashtag in the caption can
corroborate that location. A hashtag alone cannot establish a business.
An accessibility description alone cannot authorize lookup. A missing
match can trigger up to two shorter queries for the same town, region and
neighborhood. Only public place terms go to Maps. The sheet presents the
returned listing for approval and closes after the protected decision
is written. A failed write keeps the sheet open.

In development build 77 the extension can resume an existing review for
the active owner and verified post. An alternate short link must resolve
to the existing identity. Only the originating sheet can undo its request.
Later shares keep the original consent, job, revision checks and completed
record IDs. If another writer finishes first, the sheet can show the new
revision and requires a fresh tap for any remaining choice.

For both platforms, a complete numbered business address with a recognized
US or Canadian region and postcode can supply the postal town. The phone
checks the returned storefront against the tag. Numbered streets stay
local. A matching Apple listing or an exact numbered storefront with
compatible town evidence can reconcile repeated rows, including older
pending reviews. Manual choices, conflicting addresses and separate branches
remain distinct. The same reconciliation runs before foreground delivery.

## Social shares in Debug — 2026-12-27

The extension and Saved use a development-only owner folder under the
existing recipe inbox. Source links lose tracking parameters. The protected
request contains compact results, choices, a revision and completed IDs.
A movie has a separate short-lived file. A delayed save resumes on app
activation. Repeated activations of the same owner let the active check
finish and rescan for later arrivals. A change of owner cancels pending
work. The app rechecks active ownership across lookups, keeps
unresolved results separate and acknowledges each committed library write.
The same user can reopen a prior post. Unclaimed requests never transfer
to another account. Owner deletion removes the folder. Export includes
the requests and receipts without raw source media. An unused inbox
exports an empty collection. A mismatched active owner cannot read an
existing inbox. An export never changes the active owner or drains work.

In the [on-device video test](SOCIAL_IMPORT_PILOT.md#on-device-public-video-test),
choosing Mugshot for a supported public link starts a direct request.
The source platform and its media hosts see the device's network address
and request. The app strips tracking parameters from the post URL. A
signed-out, ephemeral session can use its own temporary site cookies.
No login cookies, web view, shared credential store or disk HTTP cache
participate. Only validated, same-platform short links can expand.
The reader accepts inline JSON matching the public post and creator.
It checks the playback host, response, byte count and movie signature
before opening a protected temporary file with external references disabled.
Movie and audio copies are removed when the operation returns or throws.
A forced termination can leave protected files in the system temp folder.
The app does not persist playback URLs, frame text, speech transcripts or
the original caption in the ticket. Recipe details, creator, source link
and applicable place clues follow the usual private import rules.

In [build 51](SOCIAL_IMPORT_PILOT.md#reading-the-whole-post-in-build-51),
the extension can read related text or a picture from the same share
provider. The platform can supply a cover, descriptions, captions,
location, subtitle tracks and more than one media URL. These contribute
to a single post. A known post ID or creator mismatch stops reuse.
A temporary transfer failure before any bytes arrive can use an
alternate address from the same post. Refusal stops the transfer.
When a sender offers a URL but no usable link arrives, the Debug
extension asks for a retry. It does not search Maps with a neighboring
note or image. Closing the extension cancels intake and place searches.
The device reads embedded text and uses installed speech assets.
The direct route sends no movie, images or transcript to an AI service.

In [build 67](SOCIAL_IMPORT_PILOT.md#checking-visits-and-branches-in-build-67) the phone checks up to 64 returned map rows
before shortening the review list to 12. An oversized reply
is unavailable. A failed lookup does not justify broadening
the query. Eligible public video frames can use a different
aspect ratio for local text recognition. The download,
retention, network destinations and account boundaries are
unchanged.

In [build 66](SOCIAL_IMPORT_PILOT.md#reading-names-amounts-and-subtitles-in-build-66), a public movie read may include a timed text
track inside the temporary file. Published subtitles, screen
text and speech stay separate during extraction. A competing
track can supply a warning. Its words cannot complete a
different sentence. A backup speech model must already be
installed locally for the requested language. It is used
only for the direct public post check when the primary
model or its audio format is unavailable. Neither that model
nor the embedded track expands the optional analysis of a
supplied file.

When two links resolve to the same post, an empty result can
still carry a withdrawal. The remaining request can keep it
through another check. An uncertain address or location
dispute asks for review. These decisions use the existing
owner, post, creator and revision checks. No new backend
field, upload or permission is required.

In [build 65](SOCIAL_IMPORT_PILOT.md#checking-corrections-and-retries-in-build-65), a video or directory provider can stop after
a shared link resolves. The foreground queue can keep the
verified destination and creator on that request while waiting
for a retry. The owner, active task, request and revision
must still match. A changed post or creator cannot replace
that identity. A sign-out or task cancellation drops the late
result. No new storage field or backend is needed.

A specific drink withdrawal can travel across a pending save
in the same request-scoped title checks as a cafe exclusion.
A separate prefix prevents a matching cafe name from being
removed. These comparisons are private and temporary. They
are cleared at completion and left out of exports. A kept
link can retain a partial result flag without keeping the
caption, transcript, images or media address.

In [build 64](SOCIAL_IMPORT_PILOT.md#checking-directions-and-regions-in-build-64), a single complete visit can supply a region
from the caption, speech, a subtitle or on-screen text. The
reader compares it locally with directory results. It does
not add the code or surrounding prose to a Maps request. A
conflict can clear the suggested location on the private
review row, including one shown before the video finished.
An explicitly chosen address is preserved. Existing local
fields carry the result. No new table, upload or tracking
event is involved.

In [build 63](SOCIAL_IMPORT_PILOT.md#checking-shared-titles-signs-and-recipe-cards-in-build-63), a structured title can supply a warning or a
measured recipe for review within 1,024 UTF-8 bytes. A longer
label cannot extend the original 200-character place search
window. A repeat can check one thumbnail from the same verified
link provider within a shared 2.5-second limit. Recheck the owner,
revision, lifetime and untouched state before applying an update.
A timeout must not clear a warning. No new request fields.

A reference to a business address can leave the original tag
for review when the same scene shows the name, numbered street
and town. Keep this decision local. Do not search with the
disputed text. A region code printed after a town is another
local check on the listing. Pixel checks for fractions run in
memory. The image and intermediate readings stay out of the
receipt. The Supabase and distribution contracts are unchanged.

In [build 62](SOCIAL_IMPORT_PILOT.md#checking-the-evidence-for-each-recipe-and-place-in-build-62), a public post can carry a song, book or other
title that looks like a cafe. The share extension can use a
sender-only contradiction after it defers a read. The optional
local `senderTitles` field stores SHA-256 comparisons of normalized
labels scoped to the individual request UUID. These values can
be compared with guesses. Treat them as private data. Never
send them to Maps, include them in an account export or log
them. A same-owner alias can retain earlier comparisons. Keep
at most 32 request keys and 192 comparisons. Reject an invalid
merge. Clear the comparisons on completion or abandonment.
Earlier receipts can omit the field.

The share extension can offer to apply an additional explicit
warning to the same pending link. Recheck the owner, request
and revision before writing. The person can leave the earlier
request unchanged. A completed item or a manual edit stays
separate. A new share never authorizes a background read by
itself.

A cafe tag can hold an optional public two-letter region code.
Use it locally to check the region printed with a town in a
directory result. The search query stays the same. A conflict
between the post and a city tag can clear an unconfirmed address
from a preview without removing an independent recipe. No
device location enters the check.

A second Vision pass can crop an aligned column in memory.
The crop and alternate readings stay on the device during the
check. The stored draft can contain a missing amount or a
warning. No change to Supabase, paid processing or distribution.

In [build 61](SOCIAL_IMPORT_PILOT.md#checking-the-address-and-the-serving-in-build-61),
an available timed caption can stop the location lookup before a
tagged place goes to Maps. Review the whole post again when the
remaining sources arrive. The reader can pass a rejection to the
active queue operation without writing the source text. For two
verified links to one post in the same library, reconcile an
untouched preview with a completed read before removing the
duplicate. A materially changed result stays private for review.
Keep edited and completed entries under their original ownership.
Alternate text recognition candidates and compiled patterns are
temporary. There is no new stored field or backend contract.

In [build 60](SOCIAL_IMPORT_PILOT.md#reading-coffee-guides-and-recipe-cards-in-build-60),
the local speech reader can use the timing and confidence of
individual words to compare a visit with a sign. These details
end with the read. They never enter the saved ticket, library or
directory. A list of names under an explicit coffee guide can
supply business and town queries to Apple Maps. Stop when a list
changes subject or a privacy warning spans caption fields. Check
Reel caption ownership, including identifiable public coauthors.
There is no change to storage, backend contracts or distribution.

In [build 59](SOCIAL_IMPORT_PILOT.md#reading-alternate-descriptions-in-build-59),
inspect alternate caption fields only on the verified public post.
Ignore records with conflicting post or creator identifiers.
The reading can retain a decision to withhold a place or recipe
even when the field itself was unsuitable for display. Check
those decisions before a lookup and on the final read. Compare
amounts for the same named preparation on the device. Keep
discarded alternatives out of the draft, queue and directory.
No new service, account, network destination or saved data field
is required.

In [build 58](SOCIAL_IMPORT_PILOT.md#checking-visits-and-amounts-in-build-58),
the final pass can also send a named coffee business and town
from a visit, photo, subtitle or transcript to Apple Maps.
Withhold that search for ambiguous towns, conflicting destinations,
private locations and identifiable customer or credit fields.
These are local checks and can misread an ambiguous label. An
explicit mention without a town can remain in private review.
Each read reuses identical searches. It skips supplementary
searches once 24 distinct requests have started. Skipped results
can make the reading incomplete. A written visit alone preserves
the first retry for an interrupted movie. Extra checks on amounts
stay on the device. The queue format and backend stay the same.

In [build 57](SOCIAL_IMPORT_PILOT.md#reconciling-a-caption-and-its-media-in-build-57),
the same on-device process checks whether a supplemental list
belongs to the drink in the caption. Only the minimized draft
crosses into the private queue. Evidence linking an opening card to
later narration stays in memory for the current read. A new row or
link needs review.
An explicit venue and town in the caption can start a Maps
query. Rank the returned addresses locally. A matching town
does not grant permission to save a location. There is no new
data recipient, storage format or backend contract.

In [build 56](SOCIAL_IMPORT_PILOT.md#keeping-a-preparation-with-its-drink-in-build-56)
the reader compares the draft with the amounts and method of a
preparation in the full result. This happens before saving and
requires no additional network request. A previous explicit
confirmation can return to review if a later check adds a warning.
Preserve edited cards and completed receipts. Keep uncertain
measurements in private review.

In [build 55](SOCIAL_IMPORT_PILOT.md#checking-the-whole-reading-in-build-55)
an on-device check can rule out a place or a recipe before the reader
reduces the available observations. The check covers text that would
otherwise be removed, including long speech, dense signs and interface
labels. Only the two decisions cross that boundary. A notice does not
provide a search query, ingredient or method. The normal reading still
has a separate 32 KiB limit. The notice scan accepts up to 2,048
observations and 1 MiB of text. Over that limit withhold both kinds
of suggestion. The check cannot cover material the platform, audio
service or image reader did not supply. A later warning can retract
a preview. It cannot undo an earlier search or an explicit save.

Within a read, identical name and locality searches in the same
directory mode can share one response. This includes an empty
response or temporary connection failure. Compare each requested
branch separately. Discard the shared lookup state at the end of the
read. Unverified visits stay available for private review.

A second pending share can finish a timed-out read of the same verified
post in either order. Keep the account boundary, original identity and
both sets of restrictions. Check an already completed request before
calling the reader again.

In [build 54](SOCIAL_IMPORT_PILOT.md#reviewing-incomplete-posts-in-build-54)
the reader removes supported whole-cue voice and language labels before
using speech. It does not use a speaker label in a business query.
After removing a repeated album description, check each remaining
slide description for warnings. A canceled provider operation stops
the affected read. It cannot start another directory query or replace
the queued entry with a failed result. If a second pending share reads
the same verified post after a timeout, preserve the original entry
and apply both shares' restrictions to recovered suggestions.

In [build 53](SOCIAL_IMPORT_PILOT.md#reading-cards-and-addresses-in-build-53)
the automatic Apple Maps search uses a business name and available
neighborhood and city clues. A street stays on the device for comparison
with the returned listings. This also applies to alternate names and
previously saved clues. A follow-up can use a returned place as its
search center. A manual search sends the query the person submits.
The editor can include the street in that query.

Before a directory search or preview, check the available post, video
and slide descriptions for location warnings, even when image loading
has not started. A known malformed or oversized description can hide a
warning. Suppress the cafe lookup and mark the read incomplete. Keep
independent drink evidence available for private review. This check
cannot account for warnings a platform never supplies or words that
appear only in media that has not been read yet.

When the public page has been verified but a movie or photo fails,
the original share or its pending check can keep that post identity
and creator. The retry checks both before processing more material.
Account changes, cancellation or a different revision cannot assign a
new identity to an earlier share. The failure itself and the temporary
media address are not stored. If local speech processing stops early,
only finalized phrases can inform the partial direct read. Treat it as
incomplete. A supplied file does not gain new analysis inputs on failure.

Two pending links can resolve to one post. Once the creator matches,
restrictions from either share carry into the pending read, including
when the first read has no usable details. Recovery of an interrupted
upgrade checks the creator before removing a credited bookmark. A full
TikTok URL contains the handle. A bare Reel code cannot provide it.

The reader requires no device location. The ticket can retain a pending
media check, partial findings, address candidates and a separately marked
district conflict. These are optional fields on the existing private
record. A delayed read fetches the post again under the active owner.
The ticket can retain a warning that the sender's material was
incomplete or ruled out a drink or a place. It does not queue the
original sender text or picture for another read. A failed media
check cannot turn a provisional recipe into an automatic save.
The reader checks for contact information before sending a place
query. A conflicting creator prevents reuse of an existing receipt.
The check stops on an owner change. A subsequent confirmation uses
the existing library and sync paths. There is no new server table,
analytics event or background service.

In [build 50](SOCIAL_IMPORT_PILOT.md#city-tags-and-cafe-filters-in-build-50),
a city on the validated post can scope a search for one named cafe.
Timed caption text can remain in the current reader while the video
finishes. Apple Maps receives the candidate name and city. A streetless
city tag requires an exact coffee shop in that city. Results pass the
active library check again before review. A matching frame can add a
time marker to the review. No raw text or new location permission is
needed in the saved record.

The Saved view filters the active person's local cafes, cafe visits
and cached map data. City comes from the existing pin or address.
The sheet holds proposed filters until applied. Each category has its
own selection in memory, cleared on account change. Filtering does
not send search text or require a new backend query or schema.

Build 49 reads the location on the validated, publicly accessible
Instagram Reel. A recognizable coffee business can supply its name
directly. With no category or coffee term, a bounded place name can go
to Apple Maps for an exact coffee shop check if the post has no other
findings. A failed lookup leaves the movie available to the reader.
The app checks the active library again after the lookup. A city tag
can accompany a single caption pin with an adjacent numbered street.
An optional flag on the existing private tag distinguishes that case
from a business tag. See the current automatic search fields above.
The raw Instagram location, ID, coordinates and
caption stay out of the queue. The lookup never selects a branch.

Build 48 can use a coffee business tagged in the same validated TikTok
post. The existing private cafe record can contain the name, city and
neighborhood. Its optional tag adds the street line, district and an
alternate business name supported by the caption. The reader does not
store the raw tag, its platform ID, tagged coordinates or tagged postal
code. Maps receives only a place and geographic clues. The reader
does not use the person's location or a creator profile location.
Maps candidates keep their own addresses and coordinates under the
existing review rules. The chosen Maps place follows the existing
Want to Try path. Completing the item removes the pending tag.
There is no new hosted field, provider, permission or analytics event.

Build 47 can request the same public TikTok post's photo metadata,
checking its ID, creator, visibility and photo list. It can request up to
ten ordered stills from validated TikTok hosts. Each is at most 4 MiB and
24 megapixels, with a maximum side of 8192 pixels. The reader examines
one thumbnail at a time, at most 2048 pixels on its longest side.
If the written video caption is insufficient, the reader can also check
an English WebVTT track offered for that video, capped at 64 KiB.
Photo and subtitle requests reject redirects. These inputs stay in memory.
The inbox keeps no slide images, raw text, timed cues or media URLs.
An optional source label distinguishes recovered drafts for manual review.
Existing bookmarks can be checked on request without changing owners.

Only **Save when ready**, a matching early confirmation or an explicit
retry can schedule a new on-device read in the owning app. The temporary
reader choice is mutually exclusive with a Mac session and is omitted from
export. It clears on completion or final failure. A transient connection
failure on a pending check can retry once. Removing the item, disabling
sharing or changing accounts prevents a late result from being delivered.
There is no server fallback or OpenAI request for a direct link. A Maps
lookup still sends place clues to Apple. Confirmed cafe saves retain the
existing membership sync.

In the separate [development pairing](SOCIAL_IMPORT_PILOT.md#paired-mac-test)
the active library can hold a six-hour session outside its receipts.
The operator stages a one-use file in the development app cache and
launches it with the paired UUID. After checking the active library
under the inbox lock, the app writes the pairing into its development
App Group with complete protection and backup exclusion. It removes
the consumed staging file even on a rejected claim. The
file is absent from account export and is deleted with its owner folder.
The operator chooses one of two modes. Apple developer tools check a
session folder in the App Group's `Library/Caches`. Marking the folder
ready cannot start an import.

- Fixed list mode uses a key for each approved post. A request names an
  index and a random ID. A new short code can require an Apple preview to
  match the list. No new URL goes to the Mac.
- Public video mode requires development build 43 or later. When the tester chooses
  Mugshot in Share, a single supported link without useful details can
  send its normalized HTTPS address to the paired Mac. The request omits
  query strings, fragments, cookies, account IDs and the rest of the share.
  A session-specific HMAC-SHA256 value groups repeats without putting the
  address in the filename. Each request has a new random ID. CryptoKit
  uses a separate AES-GCM key for the payloads and authenticates the session
  and full filename for requests and replies. The Mac opens only named
  requests, validates the link again and accepts a short link only after
  a direct same-platform redirect to a supported video. A deferred check
  retains a session UUID on that ticket until resolution. Previously saved
  links cannot initiate public reads when pairing or changing accounts.

There is no incoming server or local network permission. On each read the
app or extension checks owner, expiry and post identity before accepting a
result. Only the fixed list mode uses a session and index for reply binding.
Replacing a pairing or reading an expired one attempts to remove the
old cache. Owner deletion removes the key even if encrypted files remain
in the cache. The foreground reader removes the Mac pairing on normal
exit. After a forced stop the operator should check for residual files.

The public video session identifier is omitted from exported tickets.
The build 44 correction checks the existing encrypted reply for this
owner, link, creator and drink title. It requires a checked result with
measured ingredients. It cannot request media, write an edit or replace
a prior recipe version. An explicit save uses the existing editor and
version store.

The foreground reader contacts source and media hosts for authorized
posts and returns bounded caption, screen and speech evidence. Without a
caption, the Mac selects explicit places or recipe excerpts and marks the
result partial. Temporary movie, audio and frame files stay on the Mac
and are removed at the end of each handled job. A branch sign can appear in the
sheet without entering the map query. Committed records, exports and
optional sync continue through the existing flows. No new Supabase,
PostHog, push or OpenAI contract is involved.

The existing workspace stores recipe versions and linked batch references.
The local cafe save and pending operation are written together. Only the
verified place and the signed-in owner's Want to Try membership go through
the existing cafe route. The private creator tip stays on the device.
Source access, retention and rollout limits are in the
[device pilot](SOCIAL_IMPORT_PILOT.md). An ordinary preview check uses Apple
Link Presentation on the device. It can contact the source platform.
An accepted preview can add a clean canonical address and the creator
handle from that address to the original owner-scoped request. They are
part of the existing local export and deletion path. They can identify a
repeat share but cannot select a place or complete a recipe. No preview
image, platform session, query string or player URL is kept. Preview
candidates require review. A failed check leaves a private bookmark.

Verified aliases remain within one owner's inbox. Singular and plural
Instagram Reel routes compare by the exact, case-sensitive post code.
The saved source keeps its original spelling. After an interrupted richer
write, recovery can remove an older link-only record that matches the
verified post. It preserves edited drafts, completed records and other owners.
The optional caption review marker links only to a draft in this request.
Only an explicit confirmation can file that reconstructed draft.
New completed records can retain the saved name, kind and up to eight
component names, each limited to 120 characters, in the same owner-scoped
receipt. A repeat share can identify a prior result without opening the
main library. These are historical labels. The app uses the current library
names for finished items when available. Labels follow the existing export
and deletion rules. Older receipts continue to work without labels.

The share sheet checks its active owner before resuming an existing request.
It can display a small host thumbnail in memory. Up to three lookups of
place clues run together. An inconclusive city-only query can retry once
with the word Coffee. The city stays the same. The reader can suggest a
business name from a tagged recommendation within a named coffee roundup.
These suggestions require manual address selection and the raw tag is never
part of the Maps query. A late result cannot override a changed address.
In the enabled phone test, the card can check a single named branch
against other Apple Maps suggestions when the card opens or a sign
appears. The search uses the venue name and a region around the first
Maps result. The comparison uses the sign only in memory. Neither the
device position nor the sign is a query input. At most three additional
completions are resolved in sequence per check. Verified candidates can
travel with the existing private choices. A match never selects a place.
The 120-second local movie limit is independent of the optional service's
0 to 90 second timestamp range.

The separate `read-social-post` function and
[budget migration](SUPABASE_RELEASE_WORKFLOW.md) are undeployed. Both the
client and service switches default off. Only an eligible signed-in owner
can opt into analysis of an attached movie. The app sends the owner and job
IDs for authorization. Only bounded text excerpts and up to four small
frames go to OpenAI. The application database would retain an expiring
allowance and opaque job IDs, with no media or prompt storage. Model output
can propose drafts only. The normal app writers retain authority.

## Home recipe preview — 2026-12-21

An extension request enters the current owner's app-group inbox. The app
checks the account again and commits all selected recipes and their receipt
in one workspace write. It acknowledges only after that write. Manual review
uses the same writer. Guest adoption verifies the destination first. Export
and local deletion include retained owner requests. Screenshot text is read
on device. The website reader requests eligible HTTPS pages without cookies
and bounds response size and time. It never reads a social video.

A recipe portion links to an exact version. The immutable source, current
preference and actual sip remain distinguishable. A private attempt and its
chosen photos must be durable before a linked social draft starts. Retry
uses the same identity. Only an explicit next-time choice can replace an
amount. Failure of that separate save leaves the original sip in Journal.

The [new contract](SUPABASE_RELEASE_WORKFLOW.md) is local only. It preserves
the version-1 document and uses an owner check before new library media
uploads. The versioned writer never falls back to a writer that discards
the new fields. The [screen and privacy rules](HOME_RECIPES_IMPLEMENTATION.md)
apply while the preview is enabled. Older Home sections document the prior
distribution route.

## Mugsy attention and completion signals — 2026-11-25

Durable owner Home saves produce minimal stable completion receipts after the
atomic workspace write. Canonical publication and protected recovery link their
stable visit to the same Home memory when applicable. Drafts and failed writes
produce no completion. The owner-scoped native outbox retains pending signals
through offline operation and checks account ownership across awaited responses.

The backend candidate records consent, timing, completion metadata, opportunities,
attention reservations and fenced delivery outcomes. Private captions, photos,
notes and coordinates do not enter this scheduling path. Capable nearby clients
must obtain a shared-budget permit; older local schedulers remain an explicit
migration exception. [Contracts and release state](MUGSY_REMINDERS.md) supersede
older descriptions of independent optional senders for this candidate.

## The Weekly Pour — 2026-11-24

The client reads `visits` for the explicit owner, `complete` upload state and
inclusive-start/exclusive-end week, paging until the interval is exhausted.
The existing authorized hydration and image-access services remain the read
boundary. It adds saved Home attempts from that owner's durable workspace,
excluding published/duplicate records and incomplete drafts. It never reads
private-note rows for this feature.

The story is recomputed deterministically from those records; failures do not
masquerade as quiet weeks. Request identities and cancellation reject old-week
responses. Account changes clear presentation, media and pending sharing.
Export receives a separate dates/counts projection with no personal text/media.
There are no new remote writes, schema changes or notification side effects.
[Full contract and evidence](WEEKLY_POUR.md).

## Cafe verification address repair and diagnostics — 2026-10-30

Apple Maps may return multiple postal lines inside one `formattedAddressLines`
entry. Verification normalizes CR/LF boundaries to comma separators, rejects
other ASCII control characters before trimming, and retains per-entry/combined
length, provider-ID and coordinate checks. This repairs a confirmed pre-creation
503; a valid provider response previously failed Mugshot's address parser.

The `verify-cafe` endpoint still admits only server-fetched provider fields for an
authenticated live account. Its generic 503 response now has privacy-safe server
diagnostics identifying authentication/reservation/provider/persistence stage,
an allowlisted reason, and (for provider HTTP failures) the fixed provider
operation plus numeric status. No auth header, key, provider response, place ID,
actor ID or sip content is logged. Diagnostic sink failure cannot change the
safe response. Nine focused local Deno tests pass. Production function version
17 is deployed with an exact source match and a successful provider-only check;
physical original-draft recovery remains blocked by the unavailable iPhone.
Full production status is recorded
in the [incident evidence](audits/CAFE_VERIFICATION_503_2026-10-30.md).


## Interrupted photo publication — 2026-10-23

The protected outbox now stores an optional ordered set of acknowledged Storage
object paths for each frozen media plan. Composer and automatic recovery persist
each success before advancing, retain successfully uploaded objects after a
later failure, and upload only unfinished paths. Stale worker saves merge
receipts only for the exact media plan. Photo replacement or authoritative
remote absence resets receipts; legacy outboxes decode without the new field
and safely retry stable paths. One-shot edit uploads retain rollback cleanup.

Supabase HTTP transport now uses a 30-second idle request timeout and a
90-second resource limit, without waiting indefinitely for connectivity.
Publication gets a finite iOS background execution lease. Inactivity alone no
longer cancels an active visit recovery; expiration or an account/task change
cancels it, with acknowledged progress retained. New recovery passes still
require the active matching account, foreground eligibility, and a connection.
The lease is not an entitlement to finish after termination or exhausted iOS
background time.

These are client source changes with no schema, policy, bucket, or production
data mutation. See the [incident audit](audits/UPLOAD_PUBLICATION_INCIDENT_2026-10-23.md)
for evidence and the local/runtime delivery boundary.

## Cafe-backed publication recovery repair — 2026-09-24

A cafe-context publication first resolves or creates its canonical cafe, then
creates the stable visit row, uploads media, and finalizes the visit. Production
evidence exposed a break at the first boundary: the cafe INSERT policy allowed a
live account to submit, but PostgREST's requested representation also evaluated
the cafe SELECT policy before the original AFTER INSERT admission receipt was
observable. The transaction rolled back, leaving no cafe, visit, or Storage
object. The account-scoped frozen submission correctly remained local and
retryable, which drove the recovery banner.

Migration `20260924153000_repair_cafe_insert_returning.sql` moves the private
admission receipt to a BEFORE INSERT trigger, defers its cafe foreign key until
the row exists, and makes the existing authorization lookup observe that
same-statement receipt. It neither exposes an unverified cafe to another account
nor changes visit ownership, audience, upload, or cleanup rules. The exact
`INSERT ... RETURNING` and cross-account privacy cases pass hermetically and in
the complete hosted contract suite. Production is configured at migration 181.
A rolled-back production check using the affected account context passed without
leaving a row; protected content fingerprints, visit and Storage counts, and
bucket visibility remained unchanged.

## Home Sip V3 composer and publication data flow — 2026-09-18

The central Home composer now coordinates setup, optional preparation, capture,
shared reflection, local private save, and optional publication without handing
navigation to the Journal library. It continues to use the account-scoped Home
workspace as authority for recipes, immutable versions, attempts, sessions,
drafts, media names, conflicts, and pending synchronization.

Each attempt freezes the chosen recipe-version targets and stores actuals only
when entered or measured. New reflection and custom-actual properties are
optional additive fields in the existing versioned JSON document. Legacy Coffee
templates and unknown method identifiers decode without destructive rewriting.
Async media/private-save work verifies the originating account before committing.

Share creates or reuses a separate stable Sip publication draft only after the
attempt is local. Its projection includes publishable reflection and explicitly
selected preparation evidence. Recipe instructions can enter the post only via
an authorized exact-version Full details attachment; linked recipes do not
recurse. Private note, next-time note, inventory, local file paths, and
unselected content are excluded. Confirmed post success alone marks the Home
attempt published; retry retains the operation identity.

No schema, migration, bucket, RLS, Edge Function, schedule, or production data
changed for V3. Existing workspace/publication contracts remain the backend
transport and enforcement boundary.

The focused data-flow runtime gate passes on iOS 27.0: all 30 Home workspace
tests preserve targets/actuals, versions, conflicts, sessions, account isolation,
media recovery, and publication state; central setup-first routing and an
unrated/photo-free two-surface Quick Log private save also pass. This evidence
uses the installed Xcode 26.2 toolchain against the iOS 27 runtime and does not
substitute iOS 26.3 for a failing current-runtime path.


## Native Home workspace — 2026-09-16

The default-on Home/Recipes implementation owns atomic account-scoped recipes,
attempts, drafts, preparation sessions, batch progress, preferences, conflict
state, and immutable version references. The additive owner-bound workspace RPC
mirrors recipe identities and versions without fabricating visits. Targets and
actuals remain separate, and unknown values stay unknown.

Private attempt photos use generated owner-prefixed paths in the existing private
Home bucket with durable upload receipts and authenticated downloads. Versioned
linked-component progress and optional metric layouts persist in the workspace.
Conflicts pause remote synchronization without blocking local saves; explicit
reconciliation preserves historical versions, attempts, and in-progress sessions.
Shared recipe content uses nested per-type allowlists and never recursively
publishes linked instructions.

All 65 SQL contracts and real Auth/Data API/private Storage round-trips passed
against an isolated database containing all 177 migrations. Conflicts return HTTP
409 immediately. Home unrated posts use the existing zero-score wire sentinel
without creating a user rating or rated reflection; private feedback is excluded.
The native hosted journey and all 22 Home model/store tests pass. The disposable
branch was deleted after acceptance. Production now matches all 177 migrations;
pre/post content fingerprints, counts, Storage inventory, and bucket visibility
were unchanged. The native flag defaults on and preserves an explicit stored-off
rollback. See [data ownership and rollout state](HOME_RECIPES_IMPLEMENTATION.md).

Build 0.5.3 (8) historically adds a UI-only under-construction gate at central
Add > Log a Sip > Home. Current source removes that client gate and opens the
unified quick log without changing workspace ownership, issuing a Supabase
write merely for navigation, or changing stored recipes, attempts, drafts,
media, or conflict state.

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

## TestFlight feedback data contracts — 2026-09-14

Personal Map scores are read projections: each account-owned completed visit
contributes its V3 Mugshot score once at the canonical cafe, with legacy overall
score used only when V3 is absent. Incomplete, deleted, invalid and unrated
entries are excluded. The client paginates completed visits, deduplicates stable
visit IDs, batches an owner-only score projection and averages before one-decimal
display rounding. Cafe Pulse and Friends-map score semantics are unchanged; no
stored rating is rewritten.

Pending publication remains local frozen authority until the exact stable visit
is authoritatively complete. Recovery performs an owner-bound lookup before any
upload or creation. An authoritative absence may recreate only from a valid
frozen submission using the same IDs and object paths; lookup failure is unknown
state. Authentication and network failures pause the pass, while isolated
missing-media, invalid-payload, publication/setup and local-storage failures stay
reviewable and do not block later eligible records.

Reflection preferences and compatible-device state are caller-bound Supabase
contracts. Private occurrence and delivery rows are server-owned. The database
chooses eligible owner-bound targets from completed visits, while the client
stores only a pending route for the active matching account. Reminder delivery
is independent of social Activity history and badge state.

Production migrations `20260914191634` and `20260914204700` own these contracts.
The follow-up bounds each deterministic APNs collapse identifier to the
occurrence UUID. The rollback switch migrated disabled and was enabled after
deployment checks with zero activated preferences, occurrences and deliveries.
The five-minute cron and worker are live, but a device remains ineligible until
its owner explicitly saves the new preference contract and reports the supported
route capability.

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


# Real data flow status

> Current repair: [Repair and sharing status](REPAIR_SHARING_STATUS.md) supersedes
> the earlier delivery and acceptance statements below for moderation, Friends
> publication, profile sharing and the reported native bugs. Those earlier
> checkpoints remain evidence of the previous candidate, not this repair's acceptance.


Sprint 1 source adds readable `/profile/username` links, permanently reserved
handle aliases, and anonymous recipient pages in the companion PWA. Local
handle contracts and synthetic browser checks pass; these changes are not yet
production deployed or accepted on an installed app. Current delivery evidence
is tracked in [Sprint 1 delivery](SPRINT_1_TRACKER.md).

Revision-bound screening queues, workers and outward-read gates are implemented
and pass isolated hosted contracts. Private content and private notes remain
excluded; production screening is not active. See the current Sprint 1 tracker
for exact activation and runtime gates.

## Cafe catalog admission — source and isolated QA

The `verify-cafe` Edge Function accepts only an authenticated provider/ID pair.
Native Apple selections and PWA Google selections use this endpoint for new
provider records. It fetches canonical fields from the matching provider, uses
a service-only database admission function, preserves the existing provider
record ID on retries, and limits each live account to 30 attempts per hour.
Maps credentials remain server-only; errors omit raw provider details.

Manual cafe saves retain their private journal path. New manual identities are
scoped to their submitter. Raw catalog reads and the two legacy catalog-wide
RPCs require provider verification or an existing authorized content context.
Creating a reference to a guessed hidden cafe ID cannot create read access.
Provider verification is withdrawn when a catalog correction changes its fields;
shared text continues through the existing revision-bound screening workflow.
Private-only cafe fields are never submitted to OpenAI.

Migration `20260913191001` and its focused role/retry/rate contracts pass hosted
QA. This is not a production deployment claim. Google verification uses the
existing Places key; Apple uses the approved Maps-only key and `server_api` JWT
scope. Production activation still follows the release workflow.

## Authority model

Mugshot uses remote truth for durable signed-in product state and scoped local
truth for guest use, recovery, caching, and preferences. A remote success is the
commit point; local state may optimistically present or recover a command but
must not overrule an authoritative remote result.

| Domain | Authoritative source | Local role | Failure behavior |
| --- | --- | --- | --- |
| Authentication | Supabase Auth | Callback queue and last-known presentation | Fail closed for account-bound operations |
| Profile and social identity | `public.users`, sealed `profile_favorite_spots` / `profile_tagged_post_hides` / `profile_visibility_preferences`, and v4 profile projection/list RPCs | Account-scoped rendering cache plus DEBUG-only design fixture | Default to Friends plus Everyone only when the owner preference permits it; preference-off is Everyone-only and Private always fails closed |
| Visits, drinks, ratings and captions | Supabase visit schema/RPCs | Guest records, drafts and pending publication | Preserve draft/outbox until remote completion is proven |
| Visit and profile media | Supabase Storage plus metadata rows | Preview/cache and upload recovery | Resolve HTTP and durable `mugshot-storage://` values through the viewer-authorized remote pipeline, including Profile-share artwork; checkpoint protected photo uploads and retain one-shot edit rollback cleanup |
| Home recipes and coffee library | Home Workbench tables/RPC projections | Draft/template cache | Remote owner projection wins after save |
| Feed, Journal and profiles | Viewer-specific Supabase projections | Rendering cache | Keep the last valid view and show an actionable error |
| Cafe identity and detail visit cards | `public.cafes` provider rows plus viewer-scoped Supabase visit queries and RLS | Conservative read-time stitch projection and local visit fallback only when no visible remote visit is returned | Query all equivalent cafe IDs, then render only self, friend, and Everyone visits the backend permits; never mutate cafe rows or synthesize remote visibility from local history |
| Likes, comments, mentions, reactions and tags | `likes.reaction_kind`, caller-bound reaction/comment/tag RPCs, and historical `visit_reactions` compatibility rows | Optimistic UI only | Reconcile to server result; a missing additive reaction RPC falls back only to binary Like; stale account responses are discarded |
| Friends, blocks, reports and enforcement | Supabase caller-bound RPCs | Presentation cache | Privacy and block checks fail closed |
| People discovery | Production-configured invite/suppression/attribution state, caller-bound RPCs, and `people_v2` suggestion ranking | One selected contact name/phone retained only while preparing the native Messages invitation | Never upload a contact phone number or address book; Messages owns final send; suggestion signals use only viewer-visible shared Mugshots, mutual edges, recent visible interactions, and shared cafe lists; explicit opt-outs, blocks, and visibility fail closed |
| Saved cafes and cafe lists | `user_cafe_states` and cafe-list RPCs | Guest saved state and merge queue | Preserve explicit user intent until merged or dismissed |
| Activity and unread count | `activity_events` through caller-bound RPCs | Current page, pending route and app-icon presentation | Push failure never removes Activity history; successful refresh/read actions apply the authoritative unread badge |
| Push preferences and device ownership | Versioned preference/device RPCs plus `get_backend_capabilities_v1`; v3 badge capability defaults false | Installation ID, last token hint, uncertainty flag | Register v3 only for the exact authenticated account and typed build environment; malformed capability data disables remote registration |
| Nearby reminders | Shared iOS notification authorization plus local location state | Region/cooldown store | Independent of APNs delivery while still triggering one safe registration reconciliation after permission changes |
| Criterion setup preferences | Account- and criterion-scope-bound `UserDefaults` stores (`sip` plus the applicable environmental context) | Authoritative for pinned criterion names and preferred importance only | Never carry a prior visit's criterion score into a new sip; clear account-owned preferences on account deletion |
| Sip drafts | Account-scoped `SipDraftStore` metadata and local photo bundles | Authoritative until publish completion is proven | Central Add creates a new draft ID; Resume draft or Journal explicitly selects saved work, and unreadable bytes are preserved rather than deleted |
| Analytics | PostHog project | SDK queue | No private content or product identifiers |

## Compatibility behavior

The client uses versioned RPCs and treats missing functions as compatibility
states, not empty data. Existing Activity code retains a hardened legacy read
fallback. The backend now advertises additive `push_badge_sync` support while
retaining v2 device registration and delivery revalidation. Source build 5 now
loads and validates that contract at account activation, registers badge support
only through v3, and reports missing layers without disabling Activity.

Editorial Atlas reads prefer v4 profile and profile-publication list RPCs. During an
additive rollout, missing v4 reads fall back to older projections and then
apply an Everyone-only client filter to visible Mugshots; missing tagged and
Favorite Spot mutations do not invent local remote truth. Existing v3 profile,
highlight, and binary social contracts remain available to older clients, but
the new UI neither reads nor renders Profile Highlight. The new profile contract
accepts missing cafe coordinates in the native top-cafe model. Production migration
`20260928153756_tolerate_unlocated_profile_cafes.sql` omits unlocated entries
from the optional v4 top-cafe summary for already installed clients, while the
post and dedicated cafe collections retain those entries. A live authenticated
read of the affected profile now returns one public Mugshot and one cafe in
stats; protected content counts and ID fingerprints were unchanged after
deployment. The profile remains subject to the same screening, moderation,
and viewer gates. The new profile contract now requires version-1 affirmative
consent for Friends-on-profile publication
in Sprint 1 source. V2 writes record consent, legacy V1 can only disable,
and tagged Friends content also requires author consent. This migration is not
production deployed. The contract exposes only caller-bound preference writes,
and excludes Private from authored, cafe, map, tagged, and anonymous-link
projections regardless of preference.
Profile-share content consumes that same profile-published sip set, sorts it by
`created_at` descending with an ID tie-breaker, retains validated durable
private-Storage references, and resolves them only for the authenticated viewer
while rendering artwork. The signed URLs are ephemeral rendering inputs and are
not persisted into the profile or share-link contract.

Cafe provider aliases remain separate remote source rows until an explicitly
reviewed data repair is authorized. The iOS read projection stitches only an
exact normalized cafe name plus equivalent street address, or a same-name
location within 50 meters when an address is missing; matching street numbers
are required when two differently formatted non-empty addresses use the
coordinate fallback. Visit reads use the resulting ID set and continue to rely
on RLS for visibility.

## Current migration boundary

The Sprint 1 repository migration head is
`20260913023233_sprint1_readable_profile_links.sql` (not deployed). The preceding
`20260826143102_profile_editorial_atlas.sql` is the last deployed profile migration. It follows the additive reaction
migration in repository order. The profile migration is production-configured
and its expected tables/RPCs resolve in the connected project; the additive
reaction migration remains implemented and hermetically verified but undeployed.
Live production now contains 127 recorded migrations through the profile
contract, with the reaction migration still absent; worker version 6, the
minute schedule, and `push_badge_sync` remain active.
The reaction migration still requires disposable replay, the complete remote
contract suite, impact review, and an explicitly authorized live release.
The profile migration has completed production configuration; live account
behavior and replacement-TestFlight acceptance remain separate product gates.
Client capability adoption follows the order in
[the Supabase release workflow](SUPABASE_RELEASE_WORKFLOW.md).

The expressive contract is detailed in
[Post reaction contract](POST_REACTION_CONTRACT.md). Historical coffee-specific
`visit_reactions` data remains read-only compatibility data and receives no
speculative backfill.

## Non-negotiable invariants

- Never mix guest or previous-account state into a signed-in remote write.
- Never treat demo content, cached counts, or local search results as Supabase
  truth.
- Never remove a protected draft or pending submission before remote success.
- Never trust a client-supplied account ID when Auth can supply the caller.
- Never make push availability a requirement for viewing in-app Activity.


The live QA endpoint also verifies provider authentication and persistence.
Migration `20260913192620` permits service-role workers to execute the existing
PostgREST session hook. Migration `20260913193804` restores the production
website field to replayable history and includes it in shared-profile screening.
Actual QA profile projection and synthetic worker/reviewer acceptance pass;
these changes remain pending production rollout.

The 2026-09-25 data-less QA deletion journey included uploaded bytes,
fresh-session authorization, direct worker invocation, identity/media removal,
recovery without authentication, and repeated final acknowledgement. Migration
`20260925200700` repairs the acknowledgement retention clock, and production
is aligned at 182 migrations after preservation checks. Apple provider
revocation and signed-client acceptance remain separate.


Canonical shared-post text includes visible brew/equipment fields, context
criterion names, and raw notes only when explicitly shared. Reflection changes
refresh the associated screening revision. Private posts and private raw notes
are excluded. The canonical criterion projection uses an explicit key allowlist.
Discovery enrichment cannot reveal hidden cafe IDs and only aggregates admitted
public visit evidence. Migration `20260913200859` is verified on isolated QA.

Legacy reflection reads now require current visit admission, comment lists and
reply counts exclude pending comment revisions, and recipe identity lookup
requires the same authorization as recipe projection. The focused hosted
regression passes at migration `20260913202410`.

Paid catalog QA is deleted and absence verified. OpenAI and Maps credentials
are staged in production with screening disabled; this does not establish
production feature activation. Native acceptance and the asynchronous
PostHog erasure confirmation remain open.

A subsequent signed native candidate passed email sign-in, session restoration
and profile onboarding on fresh isolated QA. All 62 contracts passed together.
The native-created profile was screened and its readable endpoint and default
Friends-profile exclusion verified. That QA branch is also deleted. Remaining
native screens and provider/production acceptance are not yet established.
