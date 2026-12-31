import { createClient } from "npm:@supabase/supabase-js@2.110.8";
import { getPublicSupabaseKey } from "../_shared/public-key.ts";
import { backend, clientOptions } from "../read-social-post/backend.ts";
import { command, processOne } from "../read-social-post/jobs.ts";
import { share } from "./sheet.ts";
declare const EdgeRuntime: { waitUntil: (work: Promise<unknown>) => void };

Deno.serve((request) => {
  const project = Deno.env.get("SUPABASE_URL") ?? "";
  const publicKey = getPublicSupabaseKey();
  const { worker, enabled } = backend();
  if (!project || !publicKey || !worker || !enabled) {
    return new Response(null, { status: 503 });
  }
  return share(request, {
    project,
    secret: Deno.env.get("SOCIAL_READ_WORKER_SECRET") ?? "",
    now: Math.floor(Date.now() / 1000),
    authenticate: async (token) => {
      const auth = await createClient(project, publicKey, clientOptions).auth
        .getUser(token);
      const user = auth.data.user;
      return auth.error || !user || user.is_anonymous ? null : user.id;
    },
    command: async (actor, intent) => {
      const response = await command(worker, actor, intent);
      if (
        intent.action === "enqueue" &&
        (response as { state?: string } | null)?.state === "queued" &&
        typeof EdgeRuntime !== "undefined"
      ) {
        EdgeRuntime.waitUntil(processOne(worker).catch(() => {}));
      }
      return response;
    },
  });
});
