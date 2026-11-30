import { ownerPreviewHandler } from "./worker.ts";
import {
  type AdminClient,
  type APNSConfiguration,
  buildAPNSPayload,
  type PushDelivery,
} from "../deliver-activity/worker.ts";
const assert = (value: unknown, message: string) => {
  if (!value) throw new Error(message);
};
const grant = "10000000-0000-4000-8000-000000000001";
const nonce = "a".repeat(64), secret = "fixture-worker-secret";
const configuration: APNSConfiguration = {
  keyID: "key",
  teamID: "team",
  privateKeyPEM: "unused",
  topics: { sandbox: "co.mugshot.app.dev", production: "co.mugshot.app" },
};
const row = {
  delivery_id: "20000000-0000-4000-8000-000000000001",
  recipient_id: "30000000-0000-4000-8000-000000000001",
  device_record_id: "40000000-0000-4000-8000-000000000001",
  push_token: "a".repeat(64),
  environment: "sandbox",
  kind: "second_memory",
  deep_link: "mugshot://mugsy/log",
  expires_at: "2026-11-30T20:00:00Z",
  route_expires_at: "2027-02-28T20:00:00Z",
  claim_token: "50000000-0000-4000-8000-000000000001",
  lease_version: 1,
  attempt_count: 1,
  used_template_ids: [],
};
function mock(
  options: {
    cancelled?: boolean;
    receiptError?: boolean;
    revalidationError?: boolean;
    claimThrows?: boolean;
  } = {},
) {
  let consumed = false;
  const calls: { name: string; parameters?: Record<string, unknown> }[] = [];
  const admin: AdminClient = {
    rpc(name, parameters) {
      calls.push({ name, parameters });
      if (name === "claim_mugsy_owner_preview_v1") {
        if (options.claimThrows) throw new Error("transport lost");
        const data = consumed
          ? { eligible: false, reason: "already_consumed" }
          : { eligible: true, delivery: row };
        consumed = true;
        return Promise.resolve({ data, error: null });
      }
      if (name === "revalidate_mugsy_owner_preview_v1") {
        return Promise.resolve({
          data: { eligible: !options.cancelled },
          error: options.revalidationError ? true : null,
        });
      }
      return Promise.resolve({
        data: !options.receiptError,
        error: options.receiptError ? true : null,
      });
    },
  };
  return {
    calls,
    configuration: { admin, apns: configuration, workerSecret: secret },
  };
}
const request = (body: unknown = { grant_id: grant, nonce }, key = secret) =>
  new Request("https://preview.invalid", {
    method: "POST",
    headers: { apikey: key },
    body: JSON.stringify(body),
  });
Deno.test("preview requires worker secret and exactly one grant ID/nonce, never recipients or copy", async () => {
  const m = mock(), handler = ownerPreviewHandler(m.configuration);
  assert(
    (await handler(request(undefined, "wrong"))).status === 401,
    "worker auth bypassed",
  );
  for (
    const body of [
      { grant_id: grant, nonce, recipient_id: row.recipient_id },
      { grant_id: grant, nonce, title: "Custom" },
      { grant_id: grant },
      { grant_id: "bad", nonce },
      { grant_id: grant, nonce: "short" },
      null,
      [],
    ]
  ) {
    assert(
      (await handler(request(body))).status === 400,
      "request accepted an unsupported surface",
    );
  }
  assert(m.calls.length === 0, "invalid request reached database");
  assert(
    (await ownerPreviewHandler(null)(request())).status === 503,
    "unconfigured worker accepted a send",
  );
});
Deno.test("owner preview sends one reviewed passive diagnostic and duplicate nonce never resends", async () => {
  const m = mock();
  let sends = 0;
  const handler = ownerPreviewHandler(
    m.configuration,
    async (push: PushDelivery) => {
      sends++;
      const payload = buildAPNSPayload(push),
        envelope = payload.mugshot_mugsy as Record<string, unknown>,
        aps = payload.aps as Record<string, unknown>;
      assert(
        envelope.occurrence_id === row.delivery_id &&
          envelope.recipient_id === row.recipient_id,
        "bound destination changed",
      );
      assert(
        envelope.template_id === "second_memory_1" &&
          envelope.asset_id === "MugsyPoseCelebrate" &&
          envelope.artwork_version === 2,
        "reviewed creative changed",
      );
      assert(
        envelope.diagnostic === true && envelope.version === 1,
        "diagnostic/routing metadata missing",
      );
      assert(
        aps["mutable-content"] === 1 &&
          aps["interruption-level"] === "passive" && !aps.sound &&
          aps.badge === undefined,
        "optional presentation changed",
      );
      return { outcome: "succeeded" };
    },
  );
  assert(
    (await (await handler(request())).json()).result === "accepted",
    "receipt missing",
  );
  assert(
    (await (await handler(request())).json()).result === "not_sent" &&
      sends === 1,
    "duplicate request resent APNs",
  );
  assert(
    m.calls.every((c) =>
      ![
        "configure_mugsy_delivery_v1",
        "set_mugsy_preferences_v1",
        "enqueue_mugsy_opportunities_v1",
        "claim_mugsy_batch_v1",
      ].includes(c.name)
    ),
    "preview changed ordinary sending or consent",
  );
});
Deno.test("pause or final revalidation error consumes no further network attempt", async () => {
  for (
    const options of [{ cancelled: true }, { revalidationError: true }, {
      claimThrows: true,
    }]
  ) {
    const m = mock(options);
    let sends = 0;
    const handler = ownerPreviewHandler(m.configuration, async () => {
      sends++;
      return { outcome: "succeeded" };
    });
    await handler(request());
    await handler(request());
    assert(sends === 0, "unvalidated preview crossed APNs");
  }
});
Deno.test("ambiguous preview transport is charged unknown with no provider retry", async () => {
  const m = mock();
  let sends = 0;
  const handler = ownerPreviewHandler(m.configuration, () => {
    sends++;
    throw new Error("lost receipt");
  });
  assert(
    (await (await handler(request())).json()).result === "unknown",
    "ambiguity was hidden",
  );
  await handler(request());
  assert(sends === 1, "unknown delivery was repeated");
  assert(
    m.calls.find((c) => c.name === "complete_mugsy_owner_preview_v1")
      ?.parameters?.p_outcome === "unknown",
    "unknown became retryable",
  );
});
Deno.test("APNs acceptance with missing database receipt stays unconfirmed, without another send", async () => {
  const m = mock({ receiptError: true });
  let sends = 0;
  const handler = ownerPreviewHandler(m.configuration, async () => {
    sends++;
    return { outcome: "succeeded" };
  });
  const response = await handler(request()), result = await response.json();
  assert(
    response.status === 202 && result.result === "receipt_unconfirmed" &&
      result.providerAccepted === true,
    "receipt failure was called full acceptance",
  );
  await handler(request());
  assert(sends === 1, "database receipt failure resent accepted push");
});
Deno.test("preview readiness exposes no token, recipient, grant or secret", async () => {
  const m = mock();
  const response = await ownerPreviewHandler(m.configuration)(
    new Request("https://preview.invalid"),
  );
  const body = await response.text();
  assert(
    response.status === 200 && !body.includes(secret) &&
      !body.includes(row.push_token) && !body.includes(grant) &&
      !body.includes(row.recipient_id) && !body.includes("co.mugshot.app"),
    "readiness leaked a private value",
  );
  const readiness = JSON.parse(body);
  assert(
    readiness.sandboxTopicMatchesDev === true &&
      readiness.productionTopicMatchesApp === true,
    "correct topics not confirmed",
  );
});

Deno.test("readiness reports mismatched or missing topic configuration without changing it", async () => {
  const m = mock();
  const mismatched = {
    ...m.configuration,
    apns: {
      ...m.configuration.apns,
      topics: {
        sandbox: "old.sandbox.topic",
        production: "old.production.topic",
      },
    },
  };
  const result = await (await ownerPreviewHandler(mismatched)(
    new Request("https://preview.invalid"),
  )).json();
  assert(
    result.configured === true && result.sandboxTopicMatchesDev === false &&
      result.productionTopicMatchesApp === false,
    "mismatch was hidden",
  );
  assert(
    mismatched.apns.topics.sandbox === "old.sandbox.topic" &&
      mismatched.apns.topics.production === "old.production.topic",
    "readiness overrode configuration",
  );
  const missing = await (await ownerPreviewHandler(null)(
    new Request("https://preview.invalid"),
  )).json();
  assert(
    missing.configured === false && missing.sandboxTopicMatchesDev === false &&
      missing.productionTopicMatchesApp === false,
    "missing configuration was treated as a match",
  );
  assert(m.calls.length === 0, "readiness consumed a grant");
});
