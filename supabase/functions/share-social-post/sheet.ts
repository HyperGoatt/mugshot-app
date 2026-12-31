import { createHmac, hkdfSync, timingSafeEqual } from "node:crypto";
import {
  boundedJSON,
  type ImportCommand,
  validCommand,
} from "../read-social-post/handler.ts";

type Services = {
  now: number;
  project: string;
  secret: string;
  authenticate: (token: string) => Promise<string | null>;
  command: (actor: string, intent: ImportCommand) => Promise<unknown>;
};

const uuid = /^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$/i;
const lifetime = 86400;
function reply(status: number, body: unknown = { error: "unavailable" }) {
  return Response.json(body, {
    status,
    headers: { "Cache-Control": "no-store" },
  });
}

// Separate purpose and project from the existing random worker credential.
// The key never leaves the server. Passes have no Supabase account privileges.
function signature(services: Services, message: string) {
  const key = hkdfSync(
    "sha256",
    services.secret,
    services.project,
    "mugshot/share-social-post/v1",
    32,
  );
  return createHmac("sha256", new Uint8Array(key)).update(message).digest(
    "base64url",
  );
}

export async function share(
  request: Request,
  services: Services,
): Promise<Response> {
  if (request.method !== "POST") return reply(405);
  if (
    !services.project || services.secret.length < 32 ||
    services.secret.length > 512
  ) return reply(503);
  const auth = request.headers.get("authorization") ?? "";
  if (!/^Bearer [^\s,]{1,8192}$/i.test(auth)) return reply(401);
  if (
    request.headers.get("content-type")?.split(";")[0].trim() !==
      "application/json"
  ) return reply(415);
  const token = auth.slice(7);
  try {
    if (!token.startsWith("ms1.")) {
      const actor = await services.authenticate(token);
      if (!actor || !uuid.test(actor)) return reply(401);
      const body = await boundedJSON(request, 512).catch(() => null);
      if (!body || typeof body !== "object" || Array.isArray(body)) {
        return reply(400);
      }
      const args = body as Record<string, unknown>;
      if (
        Object.keys(args).length !== 4 || args.action !== "grant" ||
        args.version !== 2 ||
        typeof args.consentVersion !== "string" ||
        !uuid.test(args.consentVersion)
      ) return reply(400);
      if (
        typeof args.owner !== "string" ||
        args.owner.toLowerCase() !== actor.toLowerCase()
      ) return reply(403);
      // Only an active consent version returns "missing" for a fresh status ID.
      // Never create consent, a job, or a budget reservation here.
      const version = args.consentVersion.toLowerCase();
      const check = await services.command(actor, {
        version: 2,
        owner: actor,
        consentVersion: version,
        action: "status",
        job: crypto.randomUUID(),
      });
      if ((check as { state?: string } | null)?.state !== "missing") {
        return reply(403);
      }
      const expires = services.now + lifetime;
      const claims = ["ms1", actor.toLowerCase(), version, expires].join(".");
      return reply(200, {
        pass: claims + "." + signature(services, claims),
        expires,
      });
    }
    const parts = token.split(".");
    if (
      parts.length !== 5 || !uuid.test(parts[1]) || !uuid.test(parts[2]) ||
      !/^\d{10}$/.test(parts[3]) ||
      !/^[a-zA-Z0-9_-]{43}$/.test(parts[4])
    ) return reply(401);
    const [, actor, version, until, sig] = parts;
    const encode = new TextEncoder();
    if (
      +until <= services.now || +until > services.now + lifetime ||
      !timingSafeEqual(
        encode.encode(sig),
        encode.encode(signature(services, parts.slice(0, 4).join("."))),
      )
    ) return reply(401);
    const body = await boundedJSON(request, 1100000).catch(() => null);
    if (!body || typeof body !== "object" || Array.isArray(body)) {
      return reply(400);
    }
    const input = body as Record<string, unknown>;
    if (
      typeof input.owner !== "string" || input.owner.toLowerCase() !== actor ||
      typeof input.consentVersion !== "string" ||
      input.consentVersion.toLowerCase() !== version
    ) return reply(403);
    if (!validCommand(input) || input.action === "consent") return reply(400);
    if (request.signal.aborted) return reply(408);
    // Same service-only RPC as the app. It checks live account and consent
    // on every call, and reserves once per post through the existing worker.
    const data = await services.command(actor, input) as {
      state?: string;
      result?: unknown;
    } | null;
    if (data?.state === "forbidden") return reply(403);
    if (data?.state === "conflict") return reply(409);
    if (data?.state === "missing") return reply(404);
    if (data?.state === "finished" && data.result) {
      return reply(200, { state: "finished", result: data.result });
    }
    if (
      !data?.state ||
      !["queued", "processing", "failed", "cancelled", "limited", "expired"]
        .includes(data.state)
    ) return reply(502);
    return reply(200, { state: data.state });
  } catch {
    return reply(502);
  }
}
