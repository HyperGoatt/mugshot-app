import { createClient } from "npm:@supabase/supabase-js@2.110.7";
import type {
  AdminClient,
  APNSConfiguration,
} from "../deliver-activity/worker.ts";
import { getMugsyAdminKey } from "../deliver-mugsy/config.ts";
import { ownerPreviewHandler } from "./worker.ts";

const url = Deno.env.get("SUPABASE_URL"), key = getMugsyAdminKey();
const workerSecret = Deno.env.get("ACTIVITY_DELIVERY_WORKER_SECRET") ?? key;
const keyID = Deno.env.get("APNS_KEY_ID"),
  teamID = Deno.env.get("APNS_TEAM_ID"),
  privateKeyPEM = Deno.env.get("APNS_PRIVATE_KEY");
const sandbox = Deno.env.get("APNS_SANDBOX_TOPIC"),
  production = Deno.env.get("APNS_PRODUCTION_TOPIC");
const apns: APNSConfiguration | null =
  keyID && teamID && privateKeyPEM && sandbox && production
    ? { keyID, teamID, privateKeyPEM, topics: { sandbox, production } }
    : null;
const configuration = url && key && workerSecret && apns
  ? {
    workerSecret,
    apns,
    admin: createClient(url, key, {
      auth: { autoRefreshToken: false, persistSession: false },
    }) as unknown as AdminClient,
  }
  : null;
Deno.serve(ownerPreviewHandler(configuration));
