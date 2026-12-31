import { createClient } from "npm:@supabase/supabase-js@2.110.8";
import { getSecretSupabaseKey } from "../_shared/secret-key.ts";
import { boundedJSON } from "./handler.ts";
import type { ReaderWorker } from "./jobs.ts";

export const clientOptions = {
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

export function backend(): { enabled: boolean; worker: ReaderWorker | null } {
  const base = Deno.env.get("SUPABASE_URL");
  const secret = getSecretSupabaseKey();
  const apiKey = Deno.env.get("OPENAI_API_KEY");
  if (!base || !secret) return { enabled: false, worker: null };
  const enabled = Deno.env.get("SOCIAL_READ_ENABLED") === "true" && !!apiKey;
  const admin = createClient(base, secret, clientOptions);
  return {
    enabled,
    worker: {
      rpc: async (name, args) => {
        const { data, error } = await admin.rpc(name, args);
        if (error) throw Error("unavailable");
        return data;
      },
      run: async (body) => {
        if (!enabled) throw Error("unavailable");
        const response = await fetch("https://api.openai.com/v1/responses", {
          method: "POST",
          redirect: "error",
          headers: {
            "Authorization": "Bearer " + apiKey,
            "Content-Type": "application/json",
          },
          signal: AbortSignal.timeout(30000),
          body: JSON.stringify(body),
        });
        if (!response.ok) {
          await response.body?.cancel();
          throw Error("unavailable");
        }
        return await boundedJSON(response, 131072);
      },
    },
  };
}
