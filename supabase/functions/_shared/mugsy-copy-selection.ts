import registryV1 from "./mugsy-copy-v1.json" with { type: "json" };
import registryV2 from "./mugsy-copy-v2.json" with { type: "json" };
import occasions from "./mugsy-occasions-v1.json" with { type: "json" };

export interface ReviewedMugsyCopy {
  id: string;
  family: string;
  title: string;
  body: string;
  pose: string;
  asset: string;
  requires: string[];
  destination: string;
  angle?: string;
  theme?: string;
  occasion_id?: string;
}
export const approvedArtwork: Record<string, string> = {
  "welcomeWave": "MugsyPoseWave",
  "wishlistKeeper": "MugsyNoWishlist",
  "heartKeeper": "MugsyNoFavorites",
  "cafeScout": "MugsyNoCafes",
  "friendsHello": "MugsyNoFriends",
  "carefulBuilder": "MugsyComingSoon",
  "cameraCompanion": "MugsyPoseCamera",
  "journalKeeper": "MugsyPoseJournal",
  "cozyRitual": "MugsyPoseCozy",
  "firstSipCelebration": "MugsyPoseCelebrate",
  "mapExplorer": "MugsyPoseMap",
  "beanKeeper": "MugsyPoseBeans",
  "matchaMaker": "MugsyPoseMatcha",
  "pourOverBarista": "MugsyPosePourOver",
  "takeawayCompanion": "MugsyPoseTakeaway",
  "tasteExplorer": "MugsyPoseTasting",
  "helpfulGuide": "MugsyPoseGuide",
  "quietPause": "MugsyPosePause",
};
const facts: Record<string, [string, string]> = {
  first_memory: ["no_memory", "composer"],
  second_memory: ["one_memory", "composer"],
  return_memory: ["return_eligible", "composer"],
  home_memory: ["home_interest", "home"],
  photo_memory: ["photo_interest", "composer"],
  repeat_memory: ["repeat_available", "repeat"],
  weekly_pour: ["eligible_week", "weekly_pour"],
  on_this_day: ["eligible_anniversary", "memory"],
};
export const loggingFamilies = new Set(
  Object.keys(facts).filter((family) =>
    !["weekly_pour", "on_this_day"].includes(family)
  ),
);
export function validateMugsyCatalogV2(input: unknown): ReviewedMugsyCopy[] {
  const registry = input as {
    version?: unknown;
    locale?: unknown;
    templates?: unknown;
  } | null;
  if (
    registry?.version !== 2 || registry.locale !== "en" ||
    !Array.isArray(registry.templates) || registry.templates.length !== 508
  ) throw new Error("invalid_copy_registry");
  const ids = new Set<string>(), messages = new Set<string>();
  let logging = 0;
  const occasionIDs = new Set(
    occasions.occasions.map((occasion) => occasion.id),
  );
  for (const item of registry.templates) {
    const t = item as ReviewedMugsyCopy;
    const fact = facts[t?.family];
    if (
      !fact || typeof t.id !== "string" ||
      !new RegExp(`^${t.family}_[1-9][0-9]*$`).test(t.id) || ids.has(t.id) ||
      typeof t.title !== "string" || !t.title.trim() || t.title.length > 64 ||
      typeof t.body !== "string" || !t.body.trim() || t.body.length > 160 ||
      approvedArtwork[t.pose] !== t.asset || !Array.isArray(t.requires) ||
      t.requires.length !== 1 || t.requires[0] !== fact[0] ||
      t.destination !== fact[1] ||
      typeof t.angle !== "string" || !/^[a-z][a-z0-9_]{0,63}$/u.test(t.angle) ||
      typeof t.theme !== "string" || !/^[a-z][a-z0-9_]{0,63}$/u.test(t.theme) ||
      t.occasion_id !== undefined &&
        (!occasionIDs.has(t.occasion_id) || !loggingFamilies.has(t.family))
    ) throw new Error("invalid_reviewed_template");
    ids.add(t.id);
    const message = (t.title + "\n" + t.body).normalize("NFKC").toLowerCase()
      .replace(/\s+/gu, " ");
    if (messages.has(message)) throw new Error("duplicate_reviewed_message");
    messages.add(message);
    if (loggingFamilies.has(t.family)) logging++;
    else {
      const legacy = registryV1.templates.find((old) =>
        old.id === t.id && old.family === t.family
      );
      if (
        !legacy || legacy.title !== t.title || legacy.body !== t.body ||
        legacy.asset !== t.asset || legacy.pose !== t.pose
      ) throw new Error("reflection_copy_changed");
    }
  }
  if (logging !== 500) throw new Error("logging_bank_count_invalid");
  return registry.templates as ReviewedMugsyCopy[];
}
export const reviewedMugsyCopiesV2 = validateMugsyCatalogV2(registryV2);

export interface SmartCopyOpportunity {
  delivery_id: string;
  kind: string;
  catalog_version?: number;
  used_template_ids: string[];
  used_copy_hashes?: string[];
  used_angles?: string[];
  active_occasion_ids?: string[];
  frozen_copy?: ReviewedMugsyCopy | null;
}
export async function exactCopyHash(
  copy: Pick<ReviewedMugsyCopy, "title" | "body">,
): Promise<string> {
  const digest = await crypto.subtle.digest(
    "SHA-256",
    new TextEncoder().encode(copy.title + "\n" + copy.body),
  );
  return Array.from(
    new Uint8Array(digest),
    (byte) => byte.toString(16).padStart(2, "0"),
  ).join("");
}
let hashes: Promise<Map<string, string>> | undefined;
function copyHashes() {
  return hashes ??= Promise.all(
    reviewedMugsyCopiesV2.map(async (copy) =>
      [copy.id, await exactCopyHash(copy)] as const
    ),
  ).then((entries) => new Map(entries));
}
export async function chooseMugsyCopyV2(
  row: SmartCopyOpportunity,
): Promise<ReviewedMugsyCopy | null> {
  if (row.catalog_version !== 2) return null;
  const active = new Set(row.active_occasion_ids ?? []);
  const relevant = (copy: ReviewedMugsyCopy) =>
    copy.family === row.kind &&
    (!copy.occasion_id || active.has(copy.occasion_id));
  if (row.frozen_copy) {
    const copy = reviewedMugsyCopiesV2.find((copy) =>
      copy.id === row.frozen_copy?.id && relevant(copy)
    );
    if (
      !copy ||
      [
        "title",
        "body",
        "pose",
        "asset",
        "family",
        "angle",
        "theme",
        "occasion_id",
      ].some((key) =>
        copy[key as keyof ReviewedMugsyCopy] !==
          row.frozen_copy?.[key as keyof ReviewedMugsyCopy]
      )
    ) return null;
    return copy;
  }
  const fingerprints = await copyHashes(),
    used = new Set(row.used_template_ids),
    usedHashes = new Set(row.used_copy_hashes ?? []),
    angles = new Set(row.used_angles ?? []);
  let pool = reviewedMugsyCopiesV2.filter((copy) =>
    relevant(copy) && !used.has(copy.id) &&
    (!loggingFamilies.has(row.kind) ||
      (!usedHashes.has(fingerprints.get(copy.id)!) && !angles.has(copy.angle!)))
  );
  const seasonal = pool.filter((copy) => copy.occasion_id !== undefined);
  if (seasonal.length) pool = seasonal;
  pool.sort((a, b) => a.id < b.id ? -1 : a.id > b.id ? 1 : 0);
  if (!pool.length) return null;
  let hash = 2166136261;
  for (const character of row.delivery_id + ":v2") {
    hash = Math.imul(hash ^ character.charCodeAt(0), 16777619) >>> 0;
  }
  return pool[hash % pool.length];
}

export function activeMugsyOccasions(
  timezone: string | null,
  region: string | null,
  now: Date,
): string[] {
  if (!timezone || !Number.isFinite(now.getTime())) return [];
  let parts: Intl.DateTimeFormatPart[];
  try {
    parts = new Intl.DateTimeFormat("en-US", {
      timeZone: timezone,
      year: "numeric",
      month: "numeric",
      day: "numeric",
      weekday: "short",
    }).formatToParts(now);
  } catch {
    return [];
  }
  const part = (name: string) =>
    parts.find((part) => part.type === name)?.value;
  const month = Number(part("month")), day = Number(part("day"));
  const weekday = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"].indexOf(
    part("weekday") ?? "",
  ) + 1;
  return occasions.occasions.filter((occasion) =>
    (occasion.audience === "global" ||
      (region !== null && occasion.regions.includes(region))) &&
    occasion.rule.month === month && (occasion.rule.kind === "fixed"
      ? "day" in occasion.rule && occasion.rule.day === day
      : "weekday" in occasion.rule && occasion.rule.weekday === weekday &&
        "ordinal" in occasion.rule &&
        occasion.rule.ordinal === Math.floor((day - 1) / 7) + 1)
  )
    .map((occasion) => occasion.id).sort();
}
