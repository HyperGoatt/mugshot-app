import registry from "../_shared/mugsy-copy-v1.json" with { type: "json" };
import {
  type AdminClient,
  type APNSConfiguration,
  type APNSResult,
  constantTimeEqual,
  type PushDelivery,
  sendAPNS,
} from "../deliver-activity/worker.ts";
import type { MugsyDeliveryRow } from "../deliver-mugsy/worker.ts";

const protocol = "mugshot-internal-owner-preview";
const json = (value: Record<string, unknown>, status = 200) =>
  new Response(JSON.stringify({ protocol, ...value }), {
    status,
    headers: {
      "Content-Type": "application/json",
      "Cache-Control": "no-store",
    },
  });
interface Configuration {
  admin: AdminClient;
  apns: APNSConfiguration;
  workerSecret: string;
}

export function ownerPreviewHandler(
  configuration: Configuration | null,
  sender: typeof sendAPNS = sendAPNS,
) {
  return async (request: Request): Promise<Response> => {
    if (request.method === "GET") {
      return json({
        oneShotGrantRequired: true,
        globalModeChange: false,
        configured: configuration !== null,
        sandboxTopicMatchesDev: configuration?.apns.topics.sandbox ===
          "co.mugshot.app.dev",
        productionTopicMatchesApp: configuration?.apns.topics.production ===
          "co.mugshot.app",
      });
    }
    if (request.method !== "POST") {
      return json({ error: "method_not_allowed" }, 405);
    }
    if (!configuration) return json({ error: "configuration_required" }, 503);
    if (
      !constantTimeEqual(
        request.headers.get("apikey") ?? "",
        configuration.workerSecret,
      )
    ) return json({ error: "unauthorized" }, 401);
    let body: { grant_id?: unknown; nonce?: unknown };
    try {
      const text = await request.text();
      if (text.length > 1024) return json({ error: "invalid_request" }, 400);
      body = JSON.parse(text);
      if (
        !body || Array.isArray(body) ||
        Object.keys(body).sort().join(",") !== "grant_id,nonce" ||
        typeof body.grant_id !== "string" ||
        !/^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$/iu
          .test(body.grant_id) ||
        typeof body.nonce !== "string" || !/^[a-f0-9]{64}$/u.test(body.nonce)
      ) return json({ error: "invalid_request" }, 400);
    } catch {
      return json({ error: "invalid_request" }, 400);
    }
    const { admin, apns } = configuration;
    const rpc = async (name: string, parameters: Record<string, unknown>) => {
      try {
        return await admin.rpc(name, parameters);
      } catch {
        return { data: null, error: true };
      }
    };
    const claim = await rpc("claim_mugsy_owner_preview_v1", {
      p_grant_id: body.grant_id,
      p_nonce: body.nonce,
    });
    if (claim.error) return json({ error: "claim_unavailable" }, 503);
    const claimed = claim.data as {
      eligible?: unknown;
      delivery?: MugsyDeliveryRow;
      reason?: string;
    } | null;
    if (claimed?.eligible !== true || !claimed.delivery) {
      return json({
        result: "not_sent",
        reason: claimed?.reason ?? "grant_unavailable",
      });
    }
    const row = claimed.delivery;
    const copy = registry.templates.find((template) =>
      template.id === "second_memory_1" && template.family === "second_memory"
    );
    if (!copy) {
      return json(
        { result: "not_sent", error: "reviewed_copy_unavailable" },
        503,
      );
    }
    const check = await rpc("revalidate_mugsy_owner_preview_v1", {
      p_grant_id: body.grant_id,
      p_claim_token: row.claim_token,
      p_lease_version: row.lease_version,
    });
    if (
      check.error ||
      (check.data as { eligible?: unknown } | null)?.eligible !== true
    ) {
      return json({
        result: "not_sent",
        error: check.error ? "revalidation_unavailable" : "cancelled",
      }, check.error ? 503 : 200);
    }
    const push: PushDelivery = {
      ...row,
      activity_event_id: row.delivery_id,
      title: copy.title,
      body: copy.body,
      payload_kind: "mugsy",
      passive: true,
      asset_id: copy.asset,
      artwork_version: 2,
      template_id: copy.id,
      collapse_id: `mugsy:${row.delivery_id}`,
      diagnostic: true,
    };
    let result: APNSResult;
    try {
      result = await sender(push, apns);
    } catch {
      result = { outcome: "unknown", errorCode: "sender_interrupted" };
    }
    // This endpoint never retries APNs. Provider/transport ambiguity keeps the
    // consumed grant and real charge; definite retryable rejection is terminal
    // for this one explicitly requested diagnostic as well.
    const receipt = await rpc("complete_mugsy_owner_preview_v1", {
      p_grant_id: body.grant_id,
      p_claim_token: row.claim_token,
      p_lease_version: row.lease_version,
      p_outcome: result.outcome,
    });
    const accepted = result.outcome === "succeeded";
    if (receipt.error || receipt.data !== true) {
      return json(
        { result: "receipt_unconfirmed", providerAccepted: accepted },
        202,
      );
    }
    return json({
      result: accepted
        ? "accepted"
        : result.outcome === "unknown"
        ? "unknown"
        : "failed",
      providerAccepted: accepted,
    });
  };
}
