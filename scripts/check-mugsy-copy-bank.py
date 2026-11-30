#!/usr/bin/env python3
"""Editorial and packaging contracts for the reviewed Mugsy message bank."""
import collections
import datetime
import json
from pathlib import Path
import re
import unicodedata

ROOT = Path(__file__).resolve().parents[1]


def normalized(value):
    return re.sub(r"[^a-z0-9]+", " ", unicodedata.normalize("NFKC", value).casefold()).strip()


def main():
    bank = json.loads((ROOT / "supabase/functions/_shared/mugsy-copy-v2.json").read_text())
    legacy = json.loads((ROOT / "supabase/functions/_shared/mugsy-copy-v1.json").read_text())
    calendar = json.loads((ROOT / "supabase/functions/_shared/mugsy-occasions-v1.json").read_text())
    spec = json.loads((ROOT / "docs/brand/identity/mugsy-spec.json").read_text())
    poses = {p["native_case"]: p["asset_name"] for p in spec["poses"]}
    occasions = {o["id"]: o for o in calendar["occasions"]}
    errors = []

    def check(condition, message):
        if not condition:
            errors.append(message)

    check(bank.get("version") == 2 and bank.get("locale") == "en", "Reviewed v2 English registry required")
    templates = bank["templates"]
    reflection = {"weekly_pour", "on_this_day"}
    logging = [t for t in templates if t["family"] not in reflection]
    check(len(templates) == 508 and len(logging) == 500, "Exactly 500 logging messages plus eight reflection messages required")
    check(len({t["id"] for t in templates}) == len(templates), "Duplicate template IDs")
    for key in ("title", "body"):
        check(len({normalized(t[key]) for t in templates}) == len(templates), f"Duplicate normalized {key}")
    required = dict(first_memory="no_memory", second_memory="one_memory", photo_memory="photo_interest",
                    repeat_memory="repeat_available", home_memory="home_interest", return_memory="return_eligible",
                    weekly_pour="eligible_week", on_this_day="eligible_anniversary")
    forbidden = ("you haven't", "you haven’t", "you forgot", "disappointed in you", "lose your streak",
                 "losing your streak", "drink more", "buy now", "last chance", "caf" + chr(233), "caf" + chr(233) + "s")
    for t in templates:
        name = t["id"]
        check(t["family"] in required, f"Unknown family: {name}")
        check(required.get(t["family"]) in t.get("requires", []), f"Missing factual eligibility: {name}")
        check(poses.get(t["pose"]) == t["asset"], f"Unapproved pose/asset pair: {name}")
        for key, limit in (("title", 64), ("body", 160)):
            value = t[key]
            check(value == value.strip() and 0 < len(value) <= limit and "\n" not in value,
                  f"Invalid {key} length or whitespace: {name}")
            check(not any(p in value.casefold() for p in forbidden), f"Unapproved editorial phrase: {name}")
        if t["family"] not in reflection:
            check(bool(t.get("angle")) and bool(t.get("theme")), f"Missing novelty metadata: {name}")
        if t.get("occasion_id"):
            check(t["occasion_id"] in occasions, f"Unknown calendar occasion: {name}")
    check(sum(bool(t.get("occasion_id")) for t in logging) == 70, "Exactly 70 occasion messages required")
    for t in legacy["templates"]:
        if t["family"] in reflection:
            current = next((n for n in templates if n["id"] == t["id"]), {})
            check(all(current.get(k) == v for k, v in t.items()), f"Legacy reflection changed: {t['id']}")
    check(calendar.get("version") == 1 and len(occasions) == 10, "Ten reviewed calendar occasions required")
    for o in occasions.values():
        check(o["audience"] in ("global", "region"), f"Unknown audience: {o['id']}")
        check(bool(o["regions"]) == (o["audience"] == "region"), f"Invalid regional scope: {o['id']}")
        check(all(re.fullmatch(r"[A-Z]{2}", r) for r in o["regions"]), f"Invalid country code: {o['id']}")
        check(bool(o.get("source_urls")) and all(s.startswith("https://") for s in o["source_urls"]), f"Missing source: {o['id']}")
        datetime.date.fromisoformat(o["reviewed_at"])
        rule = o["rule"]
        if rule["kind"] == "fixed":
            datetime.date(2000, rule["month"], rule["day"])
        else:
            check(rule["kind"] == "nth_weekday" and 1 <= rule["weekday"] <= 7 and 1 <= rule["ordinal"] <= 5,
                  f"Invalid date rule: {o['id']}")
    if errors:
        raise SystemExit("Mugsy bank contract failed:\n" + "\n".join(errors))
    print("Mugsy bank: 500 logging + 8 reflection messages; 70 occasion messages; 10 sourced occasions")
    print("Families:", dict(sorted(collections.Counter(t["family"] for t in logging).items())))
    print("Artwork:", len({t["asset"] for t in templates}), "approved poses; novelty angles:", len({t.get("angle") for t in logging}))


if __name__ == "__main__":
    main()
