import catalog from "../_shared/mugsy-copy-v2.json" with { type: "json" };
import {
  activeMugsyOccasions,
  chooseMugsyCopyV2,
  exactCopyHash,
  reviewedMugsyCopiesV2,
  validateMugsyCatalogV2,
} from "../_shared/mugsy-copy-selection.ts";
import {
  type AdminClient,
  type APNSConfiguration,
  buildAPNSPayload,
  buildAPNSRequestHeaders,
} from "../deliver-activity/worker.ts";
import { type MugsyDeliveryRow, runMugsyBatch } from "./worker.ts";
const assert = (value: unknown, message: string) => {
  if (!value) throw new Error(message);
};
const row: MugsyDeliveryRow = {
  delivery_id: "10000000-0000-4000-8000-000000000001",
  recipient_id: "20000000-0000-4000-8000-000000000001",
  device_record_id: "30000000-0000-4000-8000-000000000001",
  push_token: "a".repeat(64),
  environment: "sandbox",
  kind: "return_memory",
  deep_link: "mugshot://mugsy/log",
  expires_at: "2026-12-31T23:59:00Z",
  route_expires_at: "2027-03-30T23:59:00Z",
  claim_token: "40000000-0000-4000-8000-000000000001",
  lease_version: 1,
  attempt_count: 1,
  used_template_ids: [],
  catalog_version: 2,
  used_copy_hashes: [],
  used_angles: [],
  active_occasion_ids: [],
};
const config: APNSConfiguration = {
  keyID: "fixture",
  teamID: "fixture",
  privateKeyPEM: "unused",
  topics: { sandbox: "co.mugshot.app.dev", production: "co.mugshot.app" },
};
Deno.test("v2 catalog validates exactly 500 reviewed logging variants plus eight unchanged reflections", () => {
  assert(
    reviewedMugsyCopiesV2.length === 508 &&
      reviewedMugsyCopiesV2.filter((c) =>
          !["weekly_pour", "on_this_day"].includes(c.family)
        ).length === 500,
    "catalog size changed",
  );
  for (
    const mutate of [
      (c: typeof catalog) => c.templates[0].asset = "RemoteUnreviewedArt",
      (c: typeof catalog) => c.templates[0].requires = ["invented_fact"],
      (c: typeof catalog) => c.templates[0].id = c.templates[1].id,
      (c: typeof catalog) =>
        c.templates[0].destination = "publish_automatically",
      (c: typeof catalog) =>
        c.templates[c.templates.length - 1].body =
          "New unreviewed reflection copy",
    ]
  ) {
    const copy = structuredClone(catalog);
    mutate(copy);
    let rejected = false;
    try {
      validateMugsyCatalogV2(copy);
    } catch {
      rejected = true;
    }
    assert(rejected, "invalid catalog reached selection");
  }
});
Deno.test("v2 selection is deterministic, stage-bound and respects exact and semantic novelty", async () => {
  const first = await chooseMugsyCopyV2(row);
  assert(first, "no ordinary return copy");
  assert(
    (await chooseMugsyCopyV2(row))?.id === first!.id,
    "selection changes on retry",
  );
  const next = await chooseMugsyCopyV2({
    ...row,
    used_copy_hashes: [await exactCopyHash(first!)],
  });
  assert(next?.id !== first!.id, "exact copy repeated");
  const newAngle = await chooseMugsyCopyV2({
    ...row,
    used_angles: [first!.angle!],
  });
  assert(
    newAngle && newAngle.angle !== first!.angle,
    "semantic angle repeated",
  );
  assert(
    await chooseMugsyCopyV2({ ...row, catalog_version: 1 }) === null,
    "legacy device got new catalog",
  );
  assert(
    await chooseMugsyCopyV2({
      ...row,
      used_template_ids: reviewedMugsyCopiesV2.filter((c) =>
        c.family === row.kind
      ).map((c) => c.id),
    }) === null,
    "exhausted pool repeated copy",
  );
  assert(
    (await chooseMugsyCopyV2({
      ...row,
      kind: "second_memory",
      active_occasion_ids: ["halloween"],
    }))?.family === "second_memory",
    "holiday bypassed lifecycle family",
  );
});
Deno.test("holiday overlays compete within the existing return opportunity and frozen retries do not retarget", async () => {
  const holiday = await chooseMugsyCopyV2({
    ...row,
    active_occasion_ids: ["halloween"],
  });
  assert(
    holiday?.occasion_id === "halloween",
    "eligible holiday was not selected",
  );
  assert(
    (await chooseMugsyCopyV2({
      ...row,
      active_occasion_ids: ["halloween"],
      frozen_copy: holiday!,
    }))?.id === holiday!.id,
    "retry changed frozen copy",
  );
  assert(
    await chooseMugsyCopyV2({ ...row, frozen_copy: holiday! }) === null,
    "expired holiday retry became evergreen or remained active",
  );
  assert(
    await chooseMugsyCopyV2({
      ...row,
      active_occasion_ids: ["halloween"],
      frozen_copy: { ...holiday!, body: "Injected body" },
    }) === null,
    "tampered frozen snapshot accepted",
  );
});
Deno.test("calendar uses actual local date and explicit region, with fourth-Thursday Thanksgiving", () => {
  const at = (date: string, tz = "UTC", region: string | null = "US") =>
    activeMugsyOccasions(tz, region, new Date(date));
  assert(
    at("2026-11-26T16:00Z").includes("us_thanksgiving"),
    "2026 Thanksgiving missing",
  );
  assert(
    at("2027-11-25T16:00Z").includes("us_thanksgiving"),
    "2027 Thanksgiving missing",
  );
  assert(
    !at("2026-11-19T16:00Z").includes("us_thanksgiving"),
    "third Thursday matched",
  );
  assert(
    !at("2026-11-26T16:00Z", "America/New_York", null).includes(
      "us_thanksgiving",
    ),
    "timezone guessed US",
  );
  assert(
    at("2026-10-01T03:00Z", "Asia/Tokyo", null).includes(
      "international_coffee_day",
    ),
    "global occasion needs a region",
  );
  assert(
    !at("2026-10-01T03:00Z", "America/Los_Angeles", "US").includes(
      "international_coffee_day",
    ),
    "UTC date replaced local date",
  );
  assert(
    activeMugsyOccasions("invalid/zone", "US", new Date()).length === 0,
    "invalid timezone guessed a date",
  );
});
function server(shadow: boolean, final = true, missingDispatch = false) {
  const calls: string[] = [];
  const admin: AdminClient = {
    async rpc(name) {
      calls.push(name);
      if (name === "claim_mugsy_batch_v2") {
        return {
          data: [{ ...row, shadow }],
          error: null,
        };
      }
      if (name === "revalidate_mugsy_delivery_v2") {
        return {
          data: {
            eligible: final,
            ...(missingDispatch ? {} : { dispatch_allowed: !shadow }),
            shadow,
            copy: await chooseMugsyCopyV2(row),
            expires_at: "2026-12-31T23:00:00Z",
          },
          error: null,
        };
      }
      return {
        data: name === "complete_mugsy_delivery_v2" ? true : 0,
        error: null,
      };
    },
  };
  return { admin, calls };
}
Deno.test("shadow selection stores decisions without APNs or delivery completion even without APNs credentials", async () => {
  const mock = server(true);
  let sends = 0;
  const result = await runMugsyBatch(mock.admin, null, 25, async () => {
    sends++;
    return { outcome: "succeeded" };
  });
  assert(
    result.shadowSelected === 1 && sends === 0 &&
      !mock.calls.includes("complete_mugsy_delivery_v2"),
    "shadow became an interruption or fake provider receipt",
  );
});
Deno.test("v2 sends exact authoritative copy and final clipped expiry with matching catalog artwork", async () => {
  const mock = server(false);
  const result = await runMugsyBatch(mock.admin, config, 25, async (push) => {
    const envelope = buildAPNSPayload(push).mugshot_mugsy as Record<
      string,
      unknown
    >;
    assert(
      envelope.version === 1 && envelope.artwork_version === 3 &&
        envelope.catalog_version === 2 && envelope.copy_version === 2,
      "catalog and artwork versions lost",
    );
    assert(
      envelope.template_id === (await chooseMugsyCopyV2(row))?.id,
      "selected identity changed",
    );
    assert(
      push.expires_at === "2026-12-31T23:00:00Z",
      "claimed TTL overrode midnight-clipped final expiry",
    );
    assert(
      buildAPNSRequestHeaders(
        push,
        { host: "fixture", topic: "fixture" },
        "fixture",
      )["apns-expiration"] === String(Date.parse(push.expires_at!) / 1000),
      "APNs did not receive final expiry",
    );
    return { outcome: "succeeded" };
  });
  assert(
    result.accepted === 1 && mock.calls.includes("complete_mugsy_delivery_v2"),
    "v2 acceptance lost its fenced completion",
  );
});
Deno.test("cancelled or incomplete dispatch authorization never reaches provider", async () => {
  for (const mock of [server(false, false), server(false, true, true)]) {
    let sends = 0;
    await runMugsyBatch(mock.admin, config, 25, async () => {
      sends++;
      return { outcome: "succeeded" };
    });
    assert(sends === 0, "missing final authorization crossed APNs");
  }
});
