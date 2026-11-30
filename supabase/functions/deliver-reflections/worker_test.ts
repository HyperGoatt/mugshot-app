import {
  buildAPNSPayload,
  type PushDelivery,
} from "../deliver-activity/worker.ts";
import registry from "../_shared/mugsy-copy-v1.json" with { type: "json" };
import { buildReflectionPush, type ReflectionDeliveryRow } from "./worker.ts";

function assert(condition: unknown, message: string): asserts condition {
  if (!condition) throw new Error(message);
}

const richReflection: PushDelivery = {
  delivery_id: "00000000-0000-4000-8000-00000000c001",
  activity_event_id: "00000000-0000-4000-8000-00000000c002",
  recipient_id: "00000000-0000-4000-8000-00000000c003",
  device_record_id: "00000000-0000-4000-8000-00000000c004",
  push_token: "synthetic-token",
  environment: "sandbox",
  title: "Your week, freshly brewed",
  body: "Your Weekly Pour is ready.",
  deep_link: "mugshot://reflection/journal",
  attempt_count: 1,
  claim_token: "00000000-0000-4000-8000-00000000c005",
  lease_version: 4,
  payload_kind: "reflection",
  reminder_kind: "weekly_reflection",
  passive: true,
  asset_id: "MugsyPoseJournal",
  artwork_version: 2,
  route_expires_at: "2099-01-01T00:00:00Z",
};

Deno.test("rich reflection requests native artwork without losing its legacy route", () => {
  const payload = buildAPNSPayload(richReflection);
  const aps = payload.aps as Record<string, unknown>;
  const route = payload.mugshot_reflection as Record<string, unknown>;
  assert(
    aps["mutable-content"] === 1,
    "reflection must request service extension",
  );
  assert(
    aps["interruption-level"] === "passive",
    "reflection must stay passive",
  );
  assert(!("sound" in aps) && !("badge" in aps), "reflection must stay quiet");
  assert(
    route.version === 1 && route.artwork_version === 2,
    "artwork contract missing",
  );
  assert(route.asset_id === "MugsyPoseJournal", "approved artwork missing");
  assert(
    route.expires_at === richReflection.route_expires_at,
    "route expiry changed",
  );
  assert(
    route.occurrence_id === richReflection.activity_event_id,
    "occurrence changed",
  );
  assert(route.recipient_id === richReflection.recipient_id, "owner changed");
  assert(
    route.deep_link === richReflection.deep_link,
    "legacy tap destination changed",
  );
  assert(
    route.reminder_kind === "weekly_reflection",
    "legacy reflection kind changed",
  );
  assert(
    !("mugshot_mugsy" in payload),
    "reflection must retain its legacy envelope",
  );
});

const now = Date.parse("2026-11-30T19:00:00Z");
const authoritativeExpiry = "2027-02-28T19:00:00.123456Z";
const reflection: ReflectionDeliveryRow = {
  delivery_id: richReflection.delivery_id,
  occurrence_id: richReflection.activity_event_id,
  recipient_id: richReflection.recipient_id,
  device_record_id: richReflection.device_record_id,
  push_token: richReflection.push_token,
  environment: richReflection.environment,
  title: richReflection.title,
  body: richReflection.body,
  deep_link: richReflection.deep_link,
  reminder_kind: "weekly_reflection",
  attempt_count: richReflection.attempt_count,
  claim_token: richReflection.claim_token,
  lease_version: richReflection.lease_version,
  collapse_id: "reflection:fixture",
  expires_at: "2026-11-30T19:15:00Z",
};

Deno.test("weekly artwork comes from the canonical reviewed family", () => {
  const push = buildReflectionPush(reflection, {
    eligible: true,
    route_expires_at: authoritativeExpiry,
  }, now);
  const reviewed = registry.templates.filter((template) =>
    template.family === "weekly_pour"
  );
  assert(reviewed.length === 4, "weekly copy family must remain reviewed");
  assert(
    reviewed.every((template) => template.asset === push.asset_id),
    "weekly asset diverged from registry",
  );
  assert(push.asset_id === "MugsyPoseJournal", "weekly must use journal pose");
  assert(push.artwork_version === 2, "expanded asset contract missing");
});

Deno.test("anniversary artwork uses the canonical heart pose", () => {
  const push = buildReflectionPush({
    ...reflection,
    reminder_kind: "on_this_day",
  }, {
    eligible: true,
    route_expires_at: authoritativeExpiry,
  }, now);
  const reviewed = registry.templates.filter((template) =>
    template.family === "on_this_day"
  );
  assert(
    reviewed.every((template) => template.asset === push.asset_id),
    "anniversary asset diverged from registry",
  );
  assert(
    push.asset_id === "MugsyNoFavorites",
    "anniversary must use heart pose",
  );
  const payload = buildAPNSPayload(push);
  const route = payload.mugshot_reflection as Record<string, unknown>;
  assert(
    route.reminder_kind === "on_this_day",
    "legacy anniversary route kind changed",
  );
  assert(
    route.asset_id === push.asset_id,
    "heart pose missing from wire payload",
  );
});

Deno.test("authoritative route expiry stays exact and separate from APNs expiry", () => {
  const push = buildReflectionPush(reflection, {
    eligible: true,
    route_expires_at: authoritativeExpiry,
  }, now);
  assert(
    push.route_expires_at === authoritativeExpiry,
    "durable route expiry must not be recomputed or rounded",
  );
  assert(
    push.expires_at === reflection.expires_at,
    "provider expiry must remain queue-owned",
  );
  assert(
    push.collapse_id === reflection.collapse_id,
    "collapse identity changed",
  );
  assert(
    push.claim_token === reflection.claim_token &&
      push.lease_version === reflection.lease_version,
    "lease fence changed",
  );
  assert(
    push.activity_event_id === reflection.occurrence_id,
    "durable occurrence changed",
  );
  assert(
    push.title === reflection.title && push.body === reflection.body,
    "private reviewed copy changed",
  );
  assert(
    push.deep_link === reflection.deep_link,
    "authoritative legacy destination changed",
  );
});

Deno.test("missing malformed or expired route metadata falls back to complete quiet text", () => {
  for (
    const expiry of [
      undefined,
      null,
      "",
      "invalid",
      1234,
      {},
      new Date(now).toISOString(),
      "2020-01-01T00:00:00Z",
    ]
  ) {
    const push = buildReflectionPush(reflection, {
      eligible: true,
      route_expires_at: expiry,
    }, now);
    const payload = buildAPNSPayload(push);
    const aps = payload.aps as Record<string, unknown>;
    const route = payload.mugshot_reflection as Record<string, unknown>;
    assert(
      push.asset_id === undefined && push.artwork_version === undefined &&
        push.route_expires_at === undefined,
      "invalid expiry must not request artwork",
    );
    assert(
      !("mutable-content" in aps),
      "text fallback must not invoke extension",
    );
    assert(
      aps["interruption-level"] === "passive" && !("sound" in aps) &&
        !("badge" in aps),
      "optional reflection must stay quiet",
    );
    assert(
      !("asset_id" in route) && !("artwork_version" in route) &&
        !("expires_at" in route),
      "partial rich envelope is unsafe",
    );
    assert(
      route.deep_link === reflection.deep_link &&
        route.recipient_id === reflection.recipient_id &&
        route.occurrence_id === reflection.occurrence_id,
      "legacy text fallback must retain tap bindings",
    );
    assert(
      (aps.alert as Record<string, unknown>).body === reflection.body,
      "fallback must retain complete message",
    );
  }
});

Deno.test("only successful immediate revalidation authorizes artwork", () => {
  for (const eligible of [undefined, false, "true", 1]) {
    const push = buildReflectionPush(reflection, {
      eligible,
      route_expires_at: authoritativeExpiry,
    }, now);
    assert(
      push.asset_id === undefined,
      "unconfirmed eligibility must not authorize artwork",
    );
  }
  assert(
    buildReflectionPush(reflection, null, now).asset_id === undefined,
    "missing revalidation must use text fallback",
  );
  assert(
    buildReflectionPush(reflection, {
      eligible: true,
      route_expires_at: authoritativeExpiry,
    }, Number.NaN).asset_id === undefined,
    "invalid current time must fail closed",
  );
});

Deno.test("queued or injected artwork metadata cannot replace immediate revalidation", () => {
  const injected = {
    ...reflection,
    badge: 99,
    asset_id: "untrusted-asset",
    artwork_version: 2,
    route_expires_at: authoritativeExpiry,
  };
  const fallback = buildReflectionPush(injected, { eligible: true }, now);
  assert(
    fallback.asset_id === undefined && fallback.route_expires_at === undefined,
    "queue metadata is not authoritative",
  );
  assert(fallback.badge === undefined, "reflection must not introduce a badge");
  const authorized = buildReflectionPush(injected, {
    eligible: true,
    route_expires_at: authoritativeExpiry,
  }, now);
  assert(
    authorized.asset_id === "MugsyPoseJournal",
    "injected asset must not override reviewed family",
  );
});

Deno.test("an unsupported runtime reflection kind cannot inherit anniversary artwork", () => {
  const unexpected = {
    ...reflection,
    reminder_kind: "unknown",
  } as unknown as ReflectionDeliveryRow;
  const push = buildReflectionPush(unexpected, {
    eligible: true,
    route_expires_at: authoritativeExpiry,
  }, now);
  assert(push.asset_id === undefined, "unknown family must fall back quietly");
});
