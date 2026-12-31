import { backend } from "../read-social-post/backend.ts";
import { scheduled } from "../read-social-post/jobs.ts";

Deno.serve((request) => {
  const { enabled, worker } = backend();
  return scheduled(
    request,
    Deno.env.get("SOCIAL_READ_WORKER_SECRET") ?? "",
    enabled ? worker : null,
  );
});
