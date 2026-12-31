import { createClient } from "npm:@supabase/supabase-js@2.110.8";
import { getPublicSupabaseKey } from "../_shared/public-key.ts";
import { backend, clientOptions } from "./backend.ts";
import { handle } from "./handler.ts";
import { command, processOne } from "./jobs.ts";

declare const EdgeRuntime: { waitUntil: (work: Promise<unknown>) => void };

Deno.serve((request) => {
  const base = Deno.env.get("SUPABASE_URL") ?? "";
  const publicKey = getPublicSupabaseKey();
  const { worker, enabled } = backend();
  if (!worker || !base || !publicKey) {
    return new Response(null, { status: 503 });
  }
  return handle(request, {
    enabled,
    authenticate: async (authorization) => {
      const viewer = createClient(base, publicKey, {
        ...clientOptions,
        global: {
          ...clientOptions.global,
          headers: { Authorization: authorization },
        },
      });
      const auth = await viewer.auth.getUser(authorization.slice(7));
      const user = auth.data.user;
      if (auth.error || !user || user.is_anonymous) return null;
      const live = await viewer.rpc("is_live_account", {
        p_subject_id: user.id,
      });
      return !live.error && live.data === true ? user.id : null;
    },
    reserve: async (actor, job) =>
      await worker.rpc("reserve_social_read_v1", {
        p_actor: actor,
        p_job: job,
      }) === true,
    settle: async (actor, job, micros) => {
      await worker.rpc("settle_social_read_v2", {
        p_actor: actor,
        p_job: job,
        p_micros: micros,
      });
    },
    command: async (actor, intent) => {
      const report = await command(worker, actor, intent);
      // Return immediately after durable handoff. Cron handles interruptions.
      if (
        enabled && intent.action === "enqueue" &&
        (report as { state?: string } | null)?.state === "queued" &&
        typeof EdgeRuntime !== "undefined"
      ) {
        EdgeRuntime.waitUntil(processOne(worker).catch(() => {}));
      }
      return report;
    },
    run: worker.run,
  });
});
