import { createClient } from "npm:@supabase/supabase-js@2.110.8";
import { getPublicSupabaseKey } from "../_shared/public-key.ts";
import { getSecretSupabaseKey } from "../_shared/secret-key.ts";
import { boundedJSON, handle } from "./handler.ts";

Deno.serve((request) => {
  const base = Deno.env.get("SUPABASE_URL") ?? "";
  const publicKey = getPublicSupabaseKey() ?? "";
  const secret = getSecretSupabaseKey() ?? "";
  const apiKey = Deno.env.get("OPENAI_API_KEY") ?? "";
  const options = {
    auth: { persistSession: false, autoRefreshToken: false },
    global: {
      fetch: (input: RequestInfo | URL, init?: RequestInit) =>
        fetch(input, {
          ...init,
          redirect: "error",
          signal: AbortSignal.timeout(10000),
        }),
    },
  };
  return handle(request, {
    enabled: Deno.env.get("SOCIAL_READ_ENABLED") === "true" &&
      !!(base && publicKey && secret && apiKey),
    authenticate: async (authorization) => {
      const viewer = createClient(base, publicKey, {
        ...options,
        global: {
          ...options.global,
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
    reserve: async (actor, job) => {
      const result = await createClient(base, secret, options).rpc(
        "reserve_social_read_v1",
        { p_actor: actor, p_job: job },
      );
      return !result.error && result.data === true;
    },
    run: async (body) => {
      const response = await fetch("https://api.openai.com/v1/responses", {
        method: "POST",
        redirect: "error",
        headers: {
          "Authorization": "Bearer " + apiKey,
          "Content-Type": "application/json",
        },
        signal: AbortSignal.any([request.signal, AbortSignal.timeout(30000)]),
        body: JSON.stringify(body),
      });
      if (!response.ok) {
        await response.body?.cancel();
        throw Error("unavailable");
      }
      return await boundedJSON(response, 131072);
    },
  });
});
