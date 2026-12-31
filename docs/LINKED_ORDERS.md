---
document_type: living
status: current
last_verified: 2026-12-31
---

# Linked orders and cafe ratings

Each friend owns a complete sip. The link lets Feed show the posts from one
coffee outing together. Joining uses an existing post ID, whether it came from
the usual Log a Sip flow just now or the person's post history. Linking,
declining and unlinking leave photos, journal entries, stars, comments and
reactions on their original posts.

## Who can link

- The inviter and recipient must be confirmed friends. Each contributes one
  complete Friends post with the same cafe ID, either a standalone sip or
  the primary sip of a cafe session. A post can belong to one group.
- An invitation lasts 48 hours. The person choosing an existing post confirms
  it was the same outing. There is no automatic match by day or check-in time.
- Any member can invite more friends from their own order. A recipient sees
  one invitation per gathering. Accepting or declining closes all invitations
  to that person for the gathering. A sender can withdraw only their own.
- The recipient must be allowed to see the inviting post, and the sender must
  be allowed to see the chosen post. Current content screening, moderation,
  friendship and block rules apply. Local text screening normally admits
  eligible posts immediately.

## Data and access

The [linked orders migration](../supabase/migrations/20261231185500_linked_orders.sql)
stores visit membership, expiring invitations and send receipts in private
tables with row security and no client grants. The group has a random ID and
no permanent host. Each membership references the original visit and its
owner. Deleting the visit removes that membership, its outgoing invitations
and its send receipts. Deleting the recipient removes their invitations.

Changing the cafe, leaving the Friends audience or losing eligibility detaches
the affected post. Unfriending cancels pending invitations between that pair.
An existing member loses access to the former friend's post unless otherwise
authorized. Blocking removes the blocker's own membership in any shared
group. Leaving or blocking preserves the other members' posts and links.

The caller supplies an authenticated session and the matching
`x-mugshot-account-id` header on every linked-order RPC. Only the session
establishes identity. A missing or stale header fails before the operation.
Mutation RPCs return a boolean acknowledgement.

When the caller's own otherwise eligible post is still awaiting screening,
invite and accept return SQLSTATE `MS001`. The operation leaves the original
post, membership, invitation and send receipt unchanged. Retry the same
post ID with the same request UUID or invitation token. A declined, expired,
inaccessible or rejected order never qualifies for that retry. The caller
cannot discover another person's screening state through this error.

| RPC | Contract |
| --- | --- |
| `get_linked_orders_v1(p_visit_ids)` | Accepts up to 500 post IDs. Returns groups for visible anchors plus the caller's incoming and outgoing pending invitations. An empty array reads just invitations. |
| `invite_linked_orders_v1(p_visit_id, p_recipient_ids, p_request_id)` | Sends one atomic batch of up to 100 distinct recipients. Reuse the same request UUID on retries. A deliberate new invitation uses a fresh UUID. |
| `accept_linked_order_v1(p_invitation_id, p_visit_id)` | Rechecks the invitation, both posts and the group. Repeating the same accepted token and visit succeeds while the membership exists. |
| `dismiss_linked_order_v1(p_invitation_id)` | Declines or withdraws according to the authenticated party. A stale or unrelated token is a no-op. |
| `leave_linked_order_v1(p_visit_id, p_group_id)` | Removes only the caller's matching order. Retrying a stale operation cannot unlink a newer group. |

Groups contain only `group_id` and authorized `visit_ids`, newest first.
The app retrieves content through ordinary authorized post reads. Invisible
members contribute no identities, photos, notes or counts. A viewer who can
see only one friend's post sees an ordinary post. A member can still manage
their own active link or pending invitations. An expired, inactive singleton
has no authority over a new group.

Invitations contain `id`, `group_id`, `source_visit_id`, `sender_id`,
`recipient_id` and `expires_at`. Repeating a send preserves a pending
token. A send receipt stores only the source, sender and operation ID so a
late retry cannot reopen a declined or withdrawn invitation. Omitting the
optional request ID provides pending-token deduplication only.

## Cafe rating privacy

The [rating migration](../supabase/migrations/20261231185600_shared_cafe_rating.sql)
follows the linked orders migration. Existing ratings retain their prior
audience. The owner can set `p_share_context_rating` through
`upsert_visit_v3_reflection_v2`. The setting and reflection are saved
atomically. Legacy reflection writes preserve the setting.

The owner retains the original stars, criteria and combined score for
Journal. A hidden rating gives other viewers a null cafe score, empty cafe
criteria and only the sip score in place of the combined score. This applies
to legacy and current detail and Feed reads and the canonical post, including
anonymous reads where permitted. An independently shared cafe note can still
appear. Hiding the rating also omits criterion names from shared screening
text and removes the public Cafe Pulse rating and descriptors. A separately
shared Next Move can remain.

`get_visit_v3_feed_projections_v2(p_visit_ids)` takes up to 100 IDs and returns
sip, context and combined scores, photo fallback and the owner's rating
visibility flag. Other viewers get a null flag in the Feed batch.
`get_visit_v3_reflection_v2(p_visit_id)` appends the flag to the v1 detail.
A public client must never fall back to a legacy write for a requested
privacy change.

## Verification and rollout

The [link contract](../supabase/tests/linked_orders_contract.sql) and
[rating contract](../supabase/tests/shared_cafe_rating_contract.sql) are
rollback-only tests for isolated synthetic fixtures. Both passed locally
in PostgreSQL 17 with fixture authentication and screening. Separate
two-connection checks covered simultaneous sends and accepts, competing
groups, withdrawal, privatization, blocking and unfriending.

Both migrations were [deployed on December 31](SUPABASE_RELEASE_WORKFLOW.md#friends-feed-contracts-deployed--2026-12-31).
Four isolated signed-in test accounts verified grouping, outsider denial,
retry and legacy and current rating privacy through the hosted API.
Live testing with friends in the iOS app remains open.

On development build 75 or later, refresh Friends or open Activity to
discover support. Use **Link orders** under your own Friends cafe post,
or **Link orders with friends** in Log a Sip. Each invitee opens the Feed
bell and chooses **View invitation**. They can log a sip or link an existing
eligible post within 48 hours. Check the in-app bell for invitations.
There is no push alert for this flow. Sending someone a post through
**Shared** is separate and never joins orders or changes the audience.
