import registry from "../_shared/mugsy-copy-v1.json" with { type: "json" };
import type { PushDelivery } from "../deliver-activity/worker.ts";

export interface ReflectionDeliveryRow {
  delivery_id: string;
  occurrence_id: string;
  recipient_id: string;
  device_record_id: string;
  push_token: string;
  environment: "sandbox" | "production";
  title: string;
  body: string;
  deep_link: string;
  reminder_kind: "on_this_day" | "weekly_reflection";
  attempt_count: number;
  claim_token: string;
  lease_version: number;
  collapse_id: string;
  expires_at: string;
}

export interface ReflectionRevalidation {
  eligible?: unknown;
  route_expires_at?: unknown;
}

/// Revalidation owns the durable route lifetime. An older backend response
/// still produces the complete legacy text/route, without requesting artwork.
export function buildReflectionPush(
  delivery: ReflectionDeliveryRow,
  revalidation: ReflectionRevalidation | null,
  now = Date.now(),
): PushDelivery {
  const family = delivery.reminder_kind === "weekly_reflection"
    ? "weekly_pour"
    : delivery.reminder_kind === "on_this_day"
    ? "on_this_day"
    : null;
  const assets = new Set(
    registry.templates.filter((template) => template.family === family).map(
      (template) => template.asset,
    ),
  );
  const asset = assets.size === 1 ? [...assets][0] : undefined;
  const expiry = revalidation?.route_expires_at;
  const hasArtwork = revalidation?.eligible === true && asset !== undefined &&
    typeof expiry === "string" && Number.isFinite(now) &&
    Number.isFinite(Date.parse(expiry)) && Date.parse(expiry) > now;

  return {
    delivery_id: delivery.delivery_id,
    activity_event_id: delivery.occurrence_id,
    recipient_id: delivery.recipient_id,
    device_record_id: delivery.device_record_id,
    push_token: delivery.push_token,
    environment: delivery.environment,
    title: delivery.title,
    body: delivery.body,
    deep_link: delivery.deep_link,
    attempt_count: delivery.attempt_count,
    claim_token: delivery.claim_token,
    lease_version: delivery.lease_version,
    payload_kind: "reflection",
    reminder_kind: delivery.reminder_kind,
    passive: true,
    collapse_id: delivery.collapse_id,
    expires_at: delivery.expires_at,
    ...(hasArtwork
      ? { asset_id: asset, artwork_version: 2, route_expires_at: expiry }
      : {}),
  };
}
