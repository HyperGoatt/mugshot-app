import { share } from "./sheet.ts";
import type { ImportCommand } from "../read-social-post/handler.ts";

function ensure(ok: boolean) {
  if (!ok) throw Error("unexpected sheet authorization");
}
const owner = crypto.randomUUID(), consentVersion = crypto.randomUUID();
const key = crypto.randomUUID(), job = crypto.randomUUID();
const version = 2;
const grant = { version, action: "grant", owner, consentVersion };
const lookup = { ...grant, action: "status", job };
const submit = {
  ...lookup,
  action: "enqueue",
  evidence: [{ kind: "caption", position: 0, text: "Coffee at the garden" }],
};

function fixture() {
  const calls: string[] = [];
  let now = 2000000000, consent = true;
  const run = (body: unknown, token = "user", secret: string = key) =>
    share(
      new Request("https://example.test", {
        method: "POST",
        headers: {
          "Authorization": "Bearer " + token,
          "Content-Type": "application/json",
        },
        body: JSON.stringify(body),
      }),
      {
        now,
        secret,
        project: "https://example.test",
        authenticate: (token) =>
          Promise.resolve(token === "user" ? owner : null),
        command: (_actor: string, cmd: ImportCommand) => {
          calls.push(cmd.action);
          if (!consent) return Promise.resolve({ state: "forbidden" });
          return Promise.resolve({
            state: cmd.action === "status" && cmd.job !== job
              ? "missing"
              : "queued",
          });
        },
      },
    );
  return {
    run,
    calls,
    expire: () => {
      now += 90000;
    },
    revoke: () => {
      consent = false;
    },
  };
}

Deno.test("only a signed-in owner with live consent can obtain an import pass", async () => {
  const { run, calls, revoke } = fixture();
  ensure((await run(grant, "wrong")).status === 401);
  ensure((await run({ ...grant, owner: crypto.randomUUID() })).status === 403);
  ensure((await run({ ...grant, extra: "untrusted" })).status === 400);
  ensure((await run(grant, "user", "bad")).status === 503);
  ensure(calls.length === 0);
  revoke();
  ensure((await run(grant)).status === 403);
  ensure(calls.join() === "status");
});

Deno.test("pass is limited to this consent and v2 job operations, never a session or consent change", async () => {
  const { run, calls, expire } = fixture();
  const issue = await run(grant);
  ensure(
    issue.status === 200 && issue.headers.get("cache-control") === "no-store",
  );
  const { pass } = await issue.json();
  ensure(typeof pass === "string" && !pass.includes(key));
  for (
    const body of [submit, lookup, { ...lookup, action: "ack" }, {
      ...lookup,
      action: "cancel",
    }]
  ) {
    ensure((await run(body, pass)).status === 200);
  }
  const before = calls.length;
  for (
    const body of [
      grant,
      { ...grant, action: "consent", enabled: true },
      { ...submit, version: 1 },
      { ...submit, owner: crypto.randomUUID() },
      { ...submit, consentVersion: crypto.randomUUID() },
      { ...submit, evidence: [] },
      { ...submit, source: "private" },
    ]
  ) {
    ensure(!(await run(body, pass)).ok);
  }
  ensure(!(await run(lookup, pass, crypto.randomUUID())).ok);
  ensure(!(await run(lookup, pass + "z")).ok);
  expire();
  ensure(!(await run(lookup, pass)).ok);
  ensure(calls.length === before);
});

Deno.test("a revoked grant cannot send evidence after local state goes stale", async () => {
  const { run, revoke } = fixture();
  const { pass } = await (await run(grant)).json();
  revoke();
  ensure((await run(submit, pass)).status === 403);
});
