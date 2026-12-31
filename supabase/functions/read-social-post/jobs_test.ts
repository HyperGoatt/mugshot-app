import { chargedMicros, handle, type Services } from "./handler.ts";
import { command, processOne, type ReaderWorker, scheduled } from "./jobs.ts";

function check(ok: unknown) {
  if (!ok) throw Error("unexpected social processing outcome");
}
const actor = "a0000000-0000-4000-8000-000000000001";
const consentVersion = "a0000000-0000-4000-8000-000000000002";
const job = "a0000000-0000-4000-8000-000000000003";
const evidence = [{
  kind: "subtitle",
  position: 119,
  text: "Maple and matcha.",
}];
const base = { version: 2, owner: actor, consentVersion };
const enqueue = { ...base, action: "enqueue", job, evidence };
const reading = { cafes: [], recipes: [], partial: false };
const response = {
  model: "gpt-6-luna",
  service_tier: "default",
  status: "completed",
  usage: {
    input_tokens: 1000,
    input_tokens_details: { cache_write_tokens: 100, cached_tokens: 400 },
    output_tokens: 200,
  },
  output: [{
    type: "message",
    content: [{ type: "output_text", text: JSON.stringify(reading) }],
  }],
};
function endpoint(enabled = true, viewer: string | null = actor) {
  const seen: Record<string, unknown>[] = [];
  const worker: ReaderWorker = {
    rpc: async (name, args) => {
      check(name === "social_read_command_v2");
      seen.push(args);
      return {
        state: args.p_action === "status" ? "finished" : "queued",
        result: reading,
        extra: "private",
      };
    },
    run: () => {
      throw Error("unexpected model call");
    },
  };
  const services: Services = {
    enabled,
    authenticate: async () => viewer,
    reserve: () => {
      throw Error("unexpected debit");
    },
    command: (user, input) => command(worker, user, input),
    run: worker.run,
  };
  const read = (body: unknown) =>
    handle(
      new Request("https://local.invalid/", {
        method: "POST",
        headers: {
          "Authorization": "Bearer test",
          "Content-Type": "application/json",
        },
        body: JSON.stringify(body),
      }),
      services,
    );
  return { read, seen };
}
Deno.test("v2 rejects malformed, unauthorized and overbudget requests before the database", async () => {
  const test = endpoint();
  for (
    const bad of [
      { ...enqueue, version: 3 },
      { ...enqueue, consentVersion: 0 },
      { ...enqueue, action: "dispatch" },
      { ...enqueue, owner: job },
      { ...enqueue, job: null },
      { ...enqueue, source: "raw" },
      { ...enqueue, evidence: [] },
      { ...enqueue, evidence: Array(25).fill(evidence[0]) },
      ...[
        { text: "instagram.com/reels/example" },
        { text: "https://tiktok.com/" },
        { text: "@creator" },
        { text: "abc".repeat(400) },
        { position: 601 },
        { kind: "audio" },
        { jpeg: "/9j/" },
        { timestamp: 1 },
      ].map((item) => ({
        ...enqueue,
        evidence: [{ ...evidence[0], ...item }],
      })),
      { ...base, job, action: "ack", result: reading },
      { ...base, action: "consent", enabled: "true" },
    ]
  ) check(!(await test.read(bad)).ok);
  check(
    test.seen.length === 0 &&
      (await endpoint(true, null).read(enqueue)).status === 401,
  );
});
Deno.test("v2 only sends validated fields and only returns private results after completion", async () => {
  const test = endpoint();
  const r = await test.read(enqueue);
  check(
    r.headers.get("Cache-Control") === "no-store" &&
      JSON.stringify(await r.json()) === '{"state":"queued"}',
  );
  check(
    test.seen[0].p_actor === actor &&
      test.seen[0].p_version === consentVersion && test.seen[0].p_job === job &&
      test.seen[0].p_enabled === null,
  );
  const status = await test.read({ ...base, job, action: "status" });
  check(
    JSON.stringify(await status.json()) ===
      JSON.stringify({ state: "finished", result: reading }),
  );
  check(
    (await test.read({ ...base, action: "consent", enabled: true })).ok &&
      test.seen[2].p_enabled === true,
  );
});
Deno.test("disabled service allows signed-in cleanup only", async () => {
  const test = endpoint(false);
  check((await test.read(enqueue)).status === 503);
  check(
    (await test.read({ ...base, action: "consent", enabled: true })).status ===
      503,
  );
  check((await test.read({ ...base, action: "consent", enabled: false })).ok);
  check((await test.read({ ...base, action: "cancel", job })).ok);
  check((await test.read({ ...base, action: "ack", job })).ok);
  check(test.seen.length === 3);
});
Deno.test("standard model token costs reconcile conservatively with rounded cache charges", () => {
  check(chargedMicros(response) === 167);
  for (
    const item of [
      null,
      { ...response, service_tier: "priority" },
      { ...response, model: "unknown" },
      { ...response, usage: { ...response.usage, output_tokens: 1801 } },
      { ...response, usage: { ...response.usage, input_tokens: 2 } },
    ]
  ) {
    check(chargedMicros(item) === null);
  }
});

function fake(
  allowed = true,
  provider: unknown = response,
  items: unknown = evidence,
) {
  const calls: string[] = [];
  let finished: Record<string, unknown> | null = null;
  const worker: ReaderWorker = {
    rpc: async (name, args) => {
      calls.push(name);
      if (name === "claim_social_read_v2") {
        return {
          handle: "private-handle",
          lease: "private-lease",
          evidence: items,
        };
      }
      check(
        args.p_handle === "private-handle" && args.p_lease === "private-lease",
      );
      if (name === "dispatch_social_read_v2") return args.p_valid && allowed;
      check(name === "complete_social_read_v2");
      finished = args;
      return null;
    },
    run: async (input) => {
      calls.push("run");
      check(
        !JSON.stringify(input).includes("private-handle") &&
          !JSON.stringify(input).includes("private-lease"),
      );
      if (provider instanceof Error) throw provider;
      return provider;
    },
  };
  return { worker, calls, finished: () => finished };
}
Deno.test("worker requires a valid lease and a fresh dispatch authorization", async () => {
  for (
    const t of [
      fake(false),
      fake(true, response, [{ ...evidence[0], text: "www.example.com" }]),
    ]
  ) {
    await processOne(t.worker);
    check(t.calls.join(",") === "claim_social_read_v2,dispatch_social_read_v2");
  }
  const ok = fake();
  await processOne(ok.worker);
  check(JSON.stringify(ok.finished()?.p_result) === JSON.stringify(reading));
  check(ok.finished()?.p_micros === 167);
});
Deno.test("worker disposes failed output while retaining possible provider charges", async () => {
  const broken = fake(true, new Error("private"));
  await processOne(broken.worker);
  check(
    broken.finished()?.p_result === null &&
      broken.finished()?.p_micros === null,
  );
  const incomplete = fake(true, { ...response, status: "incomplete" });
  await processOne(incomplete.worker);
  check(
    incomplete.finished()?.p_result === null &&
      incomplete.finished()?.p_micros === 167,
  );
});
Deno.test("scheduler accepts only scoped authentication and never returns private data", async () => {
  const secret = "demo".repeat(12);
  const test = fake();
  const req = (candidate: string) =>
    new Request("https://local.invalid", {
      method: "POST",
      headers: { Authorization: "Bearer " + candidate },
    });
  check((await scheduled(req(""), "", test.worker)).status === 503);
  check((await scheduled(req(secret), secret, null)).status === 503);
  check(
    (await scheduled(req("xxxx".repeat(12)), secret, test.worker)).status ===
      401,
  );
  check(test.calls.length === 0);
  const res = await scheduled(req(secret), secret, test.worker);
  check(
    res.status === 204 && !await res.text() &&
      test.calls.filter((x) => x === "run").length === 3,
  );
});
