import registry from "../_shared/mugsy-copy-v1.json" with { type: "json" };
import {
  chooseMugsyCopyV2,
  type ReviewedMugsyCopy,
} from "../_shared/mugsy-copy-selection.ts";
import {
  type AdminClient,
  type APNSConfiguration,
  type APNSResult,
  type PushDelivery,
  sendAPNS,
} from "../deliver-activity/worker.ts";

export interface MugsyDeliveryRow {
  delivery_id: string;
  recipient_id: string;
  device_record_id: string;
  push_token: string;
  environment: "sandbox" | "production";
  kind: string;
  deep_link: string;
  expires_at: string;
  route_expires_at: string;
  claim_token: string;
  lease_version: number;
  attempt_count: number;
  used_template_ids: string[];
  catalog_version?: 1 | 2;
  shadow?: boolean;
  used_copy_hashes?: string[];
  used_angles?: string[];
  active_occasion_ids?: string[];
  frozen_copy?: ReviewedMugsyCopy | null;
}

export function chooseMugsyCopy(row: MugsyDeliveryRow) {
  if (row.kind === "social_digest") {
    return {
      id: "social_digest_1",
      family: "social_digest",
      title: "A little company for your journal",
      body: "There are new moments from your people in Activity.",
      asset: undefined,
    };
  }
  if (row.frozen_copy) {
    const frozen = registry.templates.find((template) =>
      template.id === row.frozen_copy?.id && template.family === row.kind
    );
    if (
      !frozen ||
      ["title", "body", "asset", "pose"].some((key) =>
        frozen[key as keyof typeof frozen] !==
          row.frozen_copy?.[key as keyof ReviewedMugsyCopy]
      )
    ) return null;
    return frozen;
  }
  const pool = registry.templates.filter((template) =>
    template.family === row.kind && !row.used_template_ids.includes(template.id)
  );
  if (pool.length === 0) return null;
  // Stable per occurrence, including a known-rejected request retried later.
  let hash = 2166136261;
  for (const character of row.delivery_id) {
    hash = Math.imul(hash ^ character.charCodeAt(0), 16777619) >>> 0;
  }
  return pool[hash % pool.length];
}

export async function runMugsyBatch(
  admin: AdminClient,
  configuration: APNSConfiguration | null,
  limit = 25,
  sender: typeof sendAPNS = sendAPNS,
) {
  const queued = await admin.rpc("enqueue_mugsy_opportunities_v1", {});
  if (queued.error) throw new Error("enqueue_unavailable");
  let version2 = true;
  let claim = await admin.rpc("claim_mugsy_batch_v2", {
    p_shadow_only: configuration === null,
    p_limit: Math.min(Math.max(Math.trunc(limit), 1), 50),
  });
  const missing = (error: unknown) =>
    error !== null && typeof error === "object" &&
    ("code" in error && (error.code === "PGRST202" || error.code === "42883"));
  if (missing(claim.error) && configuration !== null) {
    version2 = false;
    claim = await admin.rpc("claim_mugsy_batch_v1", {
      p_limit: Math.min(Math.max(Math.trunc(limit), 1), 50),
    });
  }
  if (claim.error) throw new Error("claim_unavailable");
  const rows = Array.isArray(claim.data)
    ? claim.data as MugsyDeliveryRow[]
    : [];
  let providerAccepted = 0,
    accepted = 0,
    unknown = 0,
    failed = 0,
    cancelled = 0,
    shadowSelected = 0,
    receiptFailures = 0;
  // Serial dispatch makes the circuit breaker and last-moment policy checks
  // observable between sends; each account already has a reserved budget slot.
  for (const row of rows) {
    const proposed = row.catalog_version === 2
      ? await chooseMugsyCopyV2(row)
      : chooseMugsyCopy(row);
    const check = await admin.rpc(
      version2
        ? "revalidate_mugsy_delivery_v2"
        : "revalidate_mugsy_delivery_v1",
      {
        p_delivery_id: row.delivery_id,
        p_claim_token: row.claim_token,
        p_lease_version: row.lease_version,
        p_template_id: proposed?.id ?? null,
        ...(version2 ? { p_catalog_version: row.catalog_version ?? 1 } : {}),
      },
    );
    const eligibility = check.data as {
      eligible?: unknown;
      dispatch_allowed?: unknown;
      shadow?: unknown;
      copy?: ReviewedMugsyCopy;
      expires_at?: string;
    } | null;
    if (
      check.error ||
      eligibility?.eligible !== true || !proposed
    ) {
      cancelled++;
      if (check.error) receiptFailures++;
      continue;
    }
    if (version2 && eligibility.dispatch_allowed !== true) {
      if (eligibility.shadow === true) shadowSelected++;
      else cancelled++;
      continue;
    }
    const copy:
      | {
        id: string;
        title: string;
        body: string;
        asset?: string;
        angle?: string;
        theme?: string;
        occasion_id?: string;
      }
      | null
      | undefined = version2 ? eligibility.copy : proposed;
    if (
      !copy || !configuration ||
      (version2 &&
        (typeof eligibility.expires_at !== "string" ||
          !Number.isFinite(Date.parse(eligibility.expires_at))))
    ) {
      cancelled++;
      continue;
    }
    const push: PushDelivery = {
      ...row,
      activity_event_id: row.delivery_id,
      title: copy.title,
      body: copy.body,
      payload_kind: "mugsy",
      passive: true,
      asset_id: copy.asset,
      artwork_version: copy.asset
        ? row.catalog_version === 2 ? 3 : 2
        : undefined,
      catalog_version: row.catalog_version,
      copy_version: row.catalog_version,
      angle: copy.angle,
      theme: copy.theme,
      occasion_id: copy.occasion_id,
      template_id: copy.id,
      collapse_id: `mugsy:${row.delivery_id}`,
      route_expires_at: row.route_expires_at,
      expires_at: version2 ? eligibility.expires_at : row.expires_at,
    };
    let outcome: APNSResult;
    try {
      outcome = await sender(push, configuration);
    } catch {
      outcome = { outcome: "unknown", errorCode: "sender_interrupted" };
    }
    if (outcome.outcome === "succeeded") providerAccepted++;
    const receipt = await admin.rpc(
      version2 ? "complete_mugsy_delivery_v2" : "complete_mugsy_delivery_v1",
      {
        p_delivery_id: row.delivery_id,
        p_claim_token: row.claim_token,
        p_lease_version: row.lease_version,
        p_outcome: outcome.outcome,
        p_error_code: outcome.errorCode ?? null,
        p_retry_after_seconds: outcome.retryAfterSeconds ?? null,
      },
    );
    if (receipt.error || receipt.data !== true) {
      receiptFailures++;
      continue;
    }
    if (outcome.outcome === "succeeded") accepted++;
    else if (outcome.outcome === "unknown") unknown++;
    else failed++;
  }
  return {
    enqueued: queued.data ?? 0,
    claimed: rows.length,
    providerAccepted,
    accepted,
    unknown,
    failed,
    cancelled,
    shadowSelected,
    receiptFailures,
  };
}
