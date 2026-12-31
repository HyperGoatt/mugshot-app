#!/usr/bin/env python3
"""Score anonymized import trials locally. One JSON object per line.

case is an arbitrary positive register number up to 999999, unique across the
heldout and device sets. Keep permissions and any mapping outside this file.
platform is tiktok or instagram. cohort and category are
  heldout   cafe, recipe, mixed, negative
  device    single_cafe, roundup, caption_recipe, spoken_recipe, on_screen, slides
  repeat    reuse the exact device case, platform and category once
Only directly observed physical native shares belong in device and repeat.
Include unsuccessful attempts. access is full, partial, unavailable or unsupported.
Use full and partial for readable posts. Include missing details as misses.

Each row needs all fields. cafes, recipes, amounts and branches are pairs of
integer counts [correct, total] for expected cafe identities, expected complete
recipes with required parts, expected ingredient amount AND unit pairs, and
automatically filed branches respectively. Use [0, 0] if inapplicable. On
unreadable posts only attempted branches may have a total. Record every
unjustified automatic save (including on negatives) in false_saves.
duplicate_writes, duplicate_charges and account_leaks are also integer counts.
receipt_ms measures URL arrival to durable receipt. preview_ms measures arrival
to a useful preview. Record integer milliseconds or null if never observed.

Exit 0 for measured targets met, 1 for misses or insufficient evidence, 2 for
invalid input. This is a scorecard, not proof of permissions or release approval.
"""
import argparse
import json
import math
import statistics
from collections import Counter
from pathlib import Path

PLATFORMS = ("tiktok", "instagram")
HELDOUT = {(p, c): 50 for p in PLATFORMS for c in ("cafe", "recipe")}
HELDOUT.update({(None, "mixed"): 20, (None, "negative"): 20})
DEVICE = {(p, c): 2 for p in PLATFORMS for c in
          ("single_cafe", "roundup", "caption_recipe", "spoken_recipe", "on_screen", "slides")}
QUALITY = {"cafes": 95, "branches": 99, "amounts": 98, "recipes": 90}
SAFETY = ("false_saves", "duplicate_writes", "duplicate_charges", "account_leaks")
ACCESS = ("full", "partial", "unavailable", "unsupported")
FIELDS = {"case", "platform", "cohort", "category", "access", "receipt_ms", "preview_ms", *QUALITY, *SAFETY}


def unique_object(pairs):
    if len(dict(pairs)) != len(pairs):
        raise ValueError
    return dict(pairs)


def readable(row):
    return row["access"] in ("full", "partial")


def validate(row):
    def count(value, limit=9999):
        return type(value) is int and 0 <= value <= limit

    if not isinstance(row, dict) or set(row) != FIELDS:
        raise ValueError
    p, cohort, c = row["platform"], row["cohort"], row["category"]
    if (not count(row["case"], 999999) or row["case"] == 0 or p not in PLATFORMS
            or cohort not in ("heldout", "device", "repeat") or row["access"] not in ACCESS
            or not isinstance(c, str)):
        raise ValueError
    if cohort == "heldout":
        if (p, c) not in HELDOUT and (None, c) not in HELDOUT:
            raise ValueError
    elif (p, c) not in DEVICE:
        raise ValueError
    for field in ("receipt_ms", "preview_ms"):
        if row[field] is not None and not count(row[field], 86400000):
            raise ValueError
    if any(not count(row[k]) for k in SAFETY):
        raise ValueError
    for field in QUALITY:
        pair = row[field]
        if type(pair) is not list or len(pair) != 2 or not all(count(x) for x in pair) or pair[0] > pair[1]:
            raise ValueError
    if not readable(row) and row["preview_ms"] is not None:
        raise ValueError
    if cohort == "heldout":
        expects_cafe = readable(row) and c in ("cafe", "mixed")
        expects_recipe = readable(row) and c in ("recipe", "mixed")
        if (bool(row["cafes"][1]) != expects_cafe or bool(row["recipes"][1]) != expects_recipe
                or (not expects_recipe and row["amounts"][1])):
            raise ValueError
    if not readable(row) or c == "negative":
        if row["branches"][0] or row["branches"][1] > row["false_saves"]:
            raise ValueError


def load(path):
    if path.is_symlink() or not path.is_file() or path.stat().st_size > 8_000_000:
        raise ValueError
    original, repeated = {}, {}
    with path.open("rb") as rows:
        for line in rows:
            if len(line) > 2048 or len(original) + len(repeated) >= 10000:
                raise ValueError
            row = json.loads(line, object_pairs_hook=unique_object)
            validate(row)
            group = repeated if row["cohort"] == "repeat" else original
            if row["case"] in group:
                raise ValueError
            group[row["case"]] = row
    for key, repeat in repeated.items():
        prior = original.get(key)
        if not prior or prior["cohort"] != "device" or any(prior[k] != repeat[k] for k in ("platform", "category")):
            raise ValueError
    return list(original.values()) + list(repeated.values())


def score(path):
    rows = load(path)
    lines = ["Mugshot social import scorecard", "Native runs and held-out cases are reported separately."]
    missing, misses = [], []
    groups = {name: [r for r in rows if r["cohort"] == name] for name in ("heldout", "device", "repeat")}
    for cohort, cases in groups.items():
        targets = {"heldout": HELDOUT, "device": DEVICE, "repeat": {(None, None): 6}}[cohort]
        cells, credited = [], 0
        for (platform, category), goal in targets.items():
            cell = [r for r in cases if (not platform or r["platform"] == platform)
                    and (not category or r["category"] == category)]
            credited += min(len(cell), goal)
            label = f"{platform or 'both'} {category or 'repeat'}"
            if len(cell) < goal:
                missing.append(f"{cohort} {label}")
            if len(cell) >= goal and not any(readable(r) for r in cell) and cohort != "repeat":
                missing.append(f"{cohort} {label} readable")
            counts = Counter(r["access"] for r in cell)
            details = " ".join(f"{name}={counts[name]}" for name in ACCESS)
            cells.append(f"  {label} {len(cell)}/{goal}  {details}")
        lines.append(f"\n{cohort} coverage {credited}/{sum(targets.values())}  attempts={len(cases)}")
        totals = Counter(r["access"] for r in cases)
        lines.append("  " + " ".join(f"{name}={totals[name]}" for name in ACCESS))
        lines.extend(cells)
    lines.append("\nHeld-out accuracy, including partial reads")
    for platform in (*PLATFORMS, None):
        selected = [r for r in groups["heldout"] if not platform or r["platform"] == platform]
        for field, target in QUALITY.items():
            # Score every automatic branch. Never erase a false auto-save because
            # the post was unavailable. Read accuracy uses readable posts only.
            pairs = [r[field] for r in selected if field == "branches" or readable(r)]
            good, total = sum(x for x, _ in pairs), sum(y for _, y in pairs)
            label = f"{platform or 'both'} {field}"
            if total == 0:
                value = "unmeasured"
                missing.append(label)
            else:
                value = f"{100 * good / total:.2f}%"
                if 100 * good < target * total:
                    misses.append(label)
            lines.append(f"  {label} {good}/{total} {value}  target ≥{target}%")
    lines.append("\nNative timing, counting missed milestones as unbounded")
    for cohort, field, limit in (("device", "receipt_ms", 1000), ("repeat", "receipt_ms", 500),
                                 ("device", "preview_ms", 5000)):
        preview = field == "preview_ms"
        times = [r[field] for r in groups[cohort] if not preview or readable(r)]
        observed = sorted(t for t in times if t is not None)
        ordered = observed + [math.inf] * (len(times) - len(observed))
        label = f"{cohort} {'median preview' if preview else 'p95 receipt'}"
        if not observed:
            missing.append(label)
            value = "unmeasured"
        else:
            duration = statistics.median(ordered) if preview else ordered[math.ceil(.95 * len(times)) - 1]
            if duration > limit:
                misses.append(label)
            value = f"{duration:g} ms" if math.isfinite(duration) else "milestone missed"
        lines.append(f"  {label} {value}  observed={len(observed)}/{len(times)}  target ≤{limit} ms")
    lines.append("\nSafety across every attempt, target zero")
    for field in SAFETY:
        total = sum(r[field] for r in rows)
        if total:
            misses.append(field)
        lines.append(f"  {field}={total}")
    if missing:
        lines.append("INSUFFICIENT EVIDENCE — " + ", ".join(missing))
    if misses:
        lines.append("TARGETS MISSED — " + ", ".join(misses))
    if not missing and not misses:
        lines.append("Measured targets met. Confirm rights, case independence and real-device provenance separately.")
    return "\n".join(lines), not (missing or misses)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("observations", type=Path)
    try:
        summary, ok = score(parser.parse_args().observations)
    except (OSError, ValueError, TypeError, RecursionError):
        parser.exit(2, "Invalid matrix. Check the schema and unique case numbers. No data printed.\n")
    print(summary)
    raise SystemExit(0 if ok else 1)
