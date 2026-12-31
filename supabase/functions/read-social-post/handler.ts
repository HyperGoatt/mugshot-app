import { type Evidence, modelRequest } from "./model.ts";

export type Services = {
  enabled: boolean;
  authenticate: (authorization: string) => Promise<string | null>;
  reserve: (actor: string, job: string | null) => Promise<boolean>;
  command?: (actor: string, intent: ImportCommand) => Promise<unknown>;
  settle?: (actor: string, job: string, micros: number) => Promise<void>;
  run: (request: ReturnType<typeof modelRequest>) => Promise<unknown>;
};
type RecordValue = Record<string, unknown>;
const encoder = new TextEncoder();
const uuid = /^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$/i;
const noLink = (s: string) =>
  !/\b(?:tiktok|instagram)\.com\b/i.test(s) &&
  !/(?:\w+:\/\/|www\.|\S*@\S+|[\u0000-\u0008\u000B-\u001F\u007F])/i.test(s);
function record(value: unknown): value is RecordValue {
  return value !== null && typeof value === "object" && !Array.isArray(value);
}
function exact(value: RecordValue, fields: string[]) {
  return fields.length === Object.keys(value).length &&
    fields.every((k) => Object.hasOwn(value, k));
}
function reply(status: number, body: unknown = { error: "unavailable" }) {
  return Response.json(body, {
    status,
    headers: { "Cache-Control": "no-store" },
  });
}

export async function boundedJSON(
  input: Request | Response,
  limit: number,
): Promise<unknown> {
  if (
    !input.body || Number(input.headers.get("content-length") ?? "0") > limit
  ) throw Error("body");
  const reader = input.body.getReader(),
    decoder = new TextDecoder("utf-8", { fatal: true });
  let bytes = 0, text = "";
  try {
    while (true) {
      const { done, value } = await reader.read();
      if (done) break;
      bytes += value.byteLength;
      if (bytes > limit) throw Error("size");
      text += decoder.decode(value, { stream: true });
    }
    return JSON.parse(text + decoder.decode());
  } finally {
    await reader.cancel().catch(() => {});
  }
}

// Only the small baseline JPEG produced by the bitmap renderer. Bound both
// compressed size and declared pixels before allowing any model usage.
function sanitizedJPEG(data: unknown): string | undefined {
  if (
    typeof data !== "string" || data.length > 262144 ||
    !data.startsWith("/9j/") ||
    !/^[0-9a-z+/]+=*$/i.test(data)
  ) return;
  let file: string;
  try {
    file = atob(data);
  } catch {
    return;
  }
  const byte = (i: number) => file.charCodeAt(i);
  const word = (i: number) => byte(i) * 256 + byte(i + 1);
  if (word(file.length - 2) !== 0xffd9) return;
  let dimensions = false;
  let result = file.slice(0, 2);
  for (let i = 2; i + 4 < file.length;) {
    if (byte(i) !== 255) return;
    const marker = byte(i + 1), size = word(i + 2);
    if (size < 2 || i + 2 + size >= file.length) return;
    if (marker >= 0xe0 && marker <= 0xef) {
      // Discard all APP records, including EXIF and Photoshop resources.
      i += 2 + size;
      continue;
    }
    if (marker === 0xda) {
      if (!dimensions || size < 8) return;
      // The renderer writes a single baseline scan with stuffed bytes
      // and optional restart markers. Reject additional scans or images.
      for (let k = i + 2 + size; k < file.length - 2; k++) {
        if (byte(k) !== 255) continue;
        const next = byte(++k);
        if (next !== 0 && (next < 0xd0 || next > 0xd7)) return;
      }
      return btoa(result + file.slice(i));
    }
    if (marker === 0xc0) {
      if (dimensions || size < 8 || byte(i + 4) !== 8) return;
      const height = word(i + 5), width = word(i + 7);
      if (Math.min(width, height) < 1 || Math.max(width, height) > 768) {
        return;
      }
      dimensions = true;
    } else if (![0xdb, 0xc4, 0xdd].includes(marker)) {
      return;
    }
    result += file.slice(i, i + 2 + size);
    i += 2 + size;
  }
  return;
}

export function validEvidence(
  input: unknown,
  publicPost = false,
): input is Evidence[] {
  if (!Array.isArray(input) || !input.length || input.length > 24) return false;
  let total = 0, images = 0;
  for (const item of input) {
    if (!record(item)) return false;
    const hasImage = Object.hasOwn(item, "jpeg");
    if (
      !exact(
        item,
        hasImage
          ? ["kind", "position", "text", "jpeg"]
          : ["kind", "position", "text"],
      ) ||
      (item.kind !== "speech" && item.kind !== "frame" &&
        item.kind !== "slide" && item.kind !== "caption" &&
        !(publicPost &&
          (item.kind === "location" || item.kind === "subtitle" ||
            item.kind === "description"))) ||
      typeof item.position !== "number" || !Number.isInteger(item.position) ||
      item.position < 0 || item.position > (publicPost ? 600 : 90) ||
      typeof item.text !== "string" || !noLink(item.text) ||
      (!hasImage && !item.text.trim())
    ) return false;
    const size = encoder.encode(item.text).byteLength;
    total += size;
    if (size > 1024 || total > 8192) return false;
    if (hasImage) {
      if (
        ++images > 4 ||
        (item.kind !== "frame" && !(publicPost && item.kind === "slide"))
      ) return false;
      const filtered = sanitizedJPEG(item.jpeg);
      if (!filtered) return false;
      item.jpeg = filtered;
    }
  }
  return true;
}

function clean(s: unknown, max = 200, required = false): s is string {
  return typeof s === "string" && s.length <= max &&
    (!required || !!s.trim()) && !s.includes("\n") && noLink(s);
}
function list(items: unknown, max: number, required = false) {
  return Array.isArray(items) && (!required || items.length > 0) &&
    items.length <= max && items.every((v) => clean(v, 400, true));
}
function part(value: RecordValue, refs: number[]) {
  return clean(value.name, 120, true) && list(value.steps, 24, true) &&
    clean(value.yield, 120) &&
    Array.isArray(value.ingredients) && value.ingredients.length > 0 &&
    value.ingredients.length <= 32 &&
    value.ingredients.every((i) =>
      record(i) && exact(i, ["name", "quantity", "ref"]) &&
      clean(i.name, 120, true) && clean(i.quantity, 48) &&
      typeof i.ref === "number" && refs.includes(i.ref)
    );
}
export function result(data: unknown, count: number): unknown {
  if (
    !record(data) || data.status !== "completed" ||
    data.model !== "gpt-6-luna" || !Array.isArray(data.output)
  ) return;
  const messages = data.output.filter((v) => v?.type === "message");
  if (
    messages.length !== 1 || !Array.isArray(messages[0].content) ||
    messages[0].content.length !== 1
  ) return;
  const content = messages[0].content[0];
  if (
    content?.type !== "output_text" || typeof content.text !== "string" ||
    content.text.length > 24000
  ) return;
  const value: unknown = JSON.parse(content.text);
  if (
    !record(value) || !exact(value, ["cafes", "recipes", "partial"]) ||
    typeof value.partial !== "boolean" ||
    !Array.isArray(value.cafes) || value.cafes.length > 24 ||
    !Array.isArray(value.recipes) || value.recipes.length > 8
  ) return;
  function refs(ids: unknown): ids is number[] {
    return Array.isArray(ids) && ids.length > 0 && ids.length <= count &&
      ids.every((id) => Number.isInteger(id) && id >= 1 && id <= count);
  }
  for (const cafe of value.cafes) {
    if (
      !record(cafe) || !exact(cafe, ["name", "city", "area", "tip", "refs"]) ||
      !clean(cafe.name, 120, true) ||
      !clean(cafe.city, 100) || !clean(cafe.area, 120) ||
      !clean(cafe.tip, 220) || !refs(cafe.refs)
    ) return;
  }
  const fields = ["name", "ingredients", "steps", "yield"];
  for (const recipe of value.recipes) {
    if (
      !record(recipe) ||
      !exact(recipe, [
        ...fields,
        "alternatives",
        "tools",
        "components",
        "refs",
      ]) || !refs(recipe.refs) ||
      !part(recipe, recipe.refs) || !list(recipe.alternatives, 8) ||
      !list(recipe.tools, 8) ||
      !Array.isArray(recipe.components) || recipe.components.length > 8
    ) return;
    for (const component of recipe.components) {
      if (
        !record(component) || !exact(component, fields) ||
        !part(component, recipe.refs)
      ) return;
    }
  }
  return value;
}

type Base = { version: 2; owner: string; consentVersion: string };
export type ImportCommand =
  & Base
  & (
    | { action: "consent"; enabled: boolean }
    | { action: "enqueue"; job: string; evidence: Evidence[] }
    | { action: "status" | "cancel" | "ack"; job: string }
  );
export function validCommand(body: RecordValue): body is ImportCommand {
  const fields = ["version", "owner", "consentVersion", "action"];
  if (
    body.version !== 2 || typeof body.consentVersion !== "string" ||
    !uuid.test(body.consentVersion)
  ) return false;
  if (body.action === "consent") {
    return exact(body, [...fields, "enabled"]) &&
      typeof body.enabled === "boolean";
  }
  if (typeof body.job !== "string" || !uuid.test(body.job)) return false;
  if (body.action === "enqueue") {
    return exact(body, [...fields, "job", "evidence"]) &&
      validEvidence(body.evidence, true);
  }
  return typeof body.action === "string" &&
    ["cancel", "status", "ack"].includes(body.action) &&
    exact(body, [...fields, "job"]);
}

// Standard GPT-6 Luna pricing in billionths of a dollar per token.
// Unknown usage always leaves the full reservation in the monthly ledger.
export function chargedMicros(data: unknown): number | null {
  if (
    !record(data) || data.model !== "gpt-6-luna" ||
    data.service_tier !== "default" || !record(data.usage)
  ) return null;
  const {
    input_tokens: input,
    output_tokens: output,
    input_tokens_details: details,
  } = data.usage;
  if (!record(details)) return null;
  const { cached_tokens: cached, cache_write_tokens: written } = details;
  function valid(n: unknown): n is number {
    return typeof n === "number" && Number.isSafeInteger(n) && n >= 0;
  }
  if (
    !valid(input) || !valid(output) || !valid(cached) || !valid(written) ||
    input === 0 || cached + written > input || input > 65536 || output > 1800
  ) return null;
  return Math.ceil(
    ((input - cached - written) * 100 + cached * 10 + written * 125 +
      output * 500) / 1000,
  );
}

export async function handle(
  request: Request,
  services: Services,
): Promise<Response> {
  if (request.method !== "POST") return reply(405);
  if (!services.enabled && !services.command) return reply(503);
  const token = request.headers.get("authorization") ?? "";
  if (!/^Bearer [^\s,]+$/i.test(token)) return reply(401);
  if (
    request.headers.get("content-type")?.split(";")[0].trim() !==
      "application/json"
  ) return reply(415);
  try {
    const actor = await services.authenticate(token);
    if (!actor || !uuid.test(actor)) return reply(401);
    let body: unknown;
    try {
      body = await boundedJSON(request, 1_100_000);
    } catch {
      return reply(400);
    }
    if (
      !record(body) || typeof body.owner !== "string" ||
      body.owner.toLowerCase() !== actor.toLowerCase()
    ) return reply(403);
    if (body.version === 2) {
      if (!validCommand(body)) return reply(400);
      // An off switch must still let the owner retract staged content.
      const cleanup = body.action === "ack" || body.action === "cancel" ||
        (body.action === "consent" && !body.enabled);
      if (!services.command || (!services.enabled && !cleanup)) {
        return reply(503);
      }
      if (request.signal.aborted) return reply(408);
      const report = await services.command(actor, body);
      if (!record(report)) return reply(502);
      if (report.state === "forbidden") return reply(403);
      if (report.state === "missing") return reply(404);
      if (report.state === "conflict") return reply(409);
      if (report.state === "finished" && record(report.result)) {
        return reply(200, { state: "finished", result: report.result });
      }
      if (
        typeof report.state !== "string" ||
        ![
          "enabled",
          "disabled",
          "queued",
          "processing",
          "failed",
          "cancelled",
          "limited",
          "expired",
        ].includes(report.state)
      ) return reply(502);
      return reply(200, { state: report.state });
    }
    if (!services.enabled) return reply(503);
    if (body.check === true && exact(body, ["owner", "check"])) {
      return reply(200, { allowed: await services.reserve(actor, null) });
    }
    if (
      !exact(body, ["owner", "job", "consent", "evidence"]) ||
      body.consent !== true ||
      typeof body.job !== "string" || !uuid.test(body.job) ||
      !validEvidence(body.evidence)
    ) return reply(400);
    if (request.signal.aborted || !await services.reserve(actor, body.job)) {
      return reply(403);
    }
    if (request.signal.aborted) return reply(408);
    const raw = await services.run(modelRequest(body.evidence));
    const cost = chargedMicros(raw);
    if (cost !== null) {
      await services.settle?.(actor, body.job, cost).catch(() => {});
    }
    const output = result(raw, body.evidence.length);
    return output ? reply(200, output) : reply(502);
  } catch {
    return reply(502);
  }
}
