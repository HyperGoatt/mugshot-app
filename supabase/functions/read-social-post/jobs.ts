import {
  chargedMicros,
  type ImportCommand,
  result,
  validEvidence,
} from "./handler.ts";
import { modelRequest } from "./model.ts";
import { timingSafeEqual } from "node:crypto";

export type ReaderWorker = {
  rpc: (name: string, args: Record<string, unknown>) => Promise<unknown>;
  run: (body: ReturnType<typeof modelRequest>) => Promise<unknown>;
};

// Keep user-provided identifiers distinct from server-only lease tokens.
export async function command(
  worker: ReaderWorker,
  actor: string,
  intent: ImportCommand,
): Promise<unknown> {
  return await worker.rpc("social_read_command_v2", {
    p_actor: actor,
    p_version: intent.consentVersion,
    p_action: intent.action,
    p_job: intent.action === "consent" ? null : intent.job,
    p_enabled: intent.action === "consent" ? intent.enabled : null,
    p_evidence: intent.action === "enqueue" ? intent.evidence : null,
  });
}

// The queue may deliver a message again if this process dies before dispatch.
// Once dispatch commits, an unknown outcome holds its charge and never reissues.
export async function processOne(worker: ReaderWorker): Promise<void> {
  const record = await worker.rpc("claim_social_read_v2", {});
  if (!record || typeof record !== "object") return;
  const { handle, lease, evidence } = record as Record<string, unknown>;
  if (typeof handle !== "string" || typeof lease !== "string") return;
  const identity = { p_handle: handle, p_lease: lease };
  const valid = validEvidence(evidence, true);
  const allowed = await worker.rpc("dispatch_social_read_v2", {
    ...identity,
    p_valid: valid,
  });
  if (!valid || allowed !== true) return;
  let cost: number | null = null, value: unknown = null;
  try {
    const data = await worker.run(modelRequest(evidence));
    cost = chargedMicros(data);
    value = result(data, evidence.length) ?? null;
  } catch {
    // Never log a source frame, transcript, job, provider response or credentials.
  }
  await worker.rpc("complete_social_read_v2", {
    ...identity,
    p_micros: cost,
    p_result: value,
  });
}

export async function scheduled(
  request: Request,
  secret: string,
  worker: ReaderWorker | null,
): Promise<Response> {
  const reply = (status: number) =>
    new Response(null, { status, headers: { "Cache-Control": "no-store" } });
  if (request.method !== "POST") return reply(405);
  if (!worker || secret.length < 32 || secret.length > 512) return reply(503);
  const encoder = new TextEncoder();
  const auth = encoder.encode(request.headers.get("authorization") ?? "");
  const expected = encoder.encode("Bearer " + secret);
  if (auth.length !== expected.length || !timingSafeEqual(auth, expected)) {
    return reply(401);
  }
  // Let every claimed job finish even when a sibling fails.
  const batch = await Promise.allSettled(
    Array.from({ length: 3 }, () => processOne(worker)),
  );
  return reply(
    batch.every((result) => result.status === "fulfilled") ? 204 : 503,
  );
}
