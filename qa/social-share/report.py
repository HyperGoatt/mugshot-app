#!/usr/bin/env python3
"""Summarize one development share-check session without including post identifiers."""
import argparse
import json
from collections import Counter
from pathlib import Path
from uuid import UUID

PLATFORMS = ("TikTok", "Instagram")
CASES = ("One cafe", "Cafe roundup", "Written recipe", "Spoken recipe", "Text on video", "Photo sequence")
ORIGINS = ("TikTok app", "Instagram app", "Pasted link", "Supplied media", "Local test", "Unconfirmed")
DISPLAY = ("Not checked", "Default", "Expanded", "Collapsed")
CAPTION = ("Not checked", "Complete", "Partial", "Missing", "No original caption")
FLAGS = {"url", "plainText", "attributed", "title", "multipleLinks", "incomplete",
         "shortLink", "urlOffered", "textOffered"}
COUNTS = {"movieCount", "imageCount", "audioCount"}


def load_record(path):
    if path.is_symlink() or path.stat().st_size > 4096:
        raise ValueError
    value = json.loads(path.read_bytes())
    if set(value) != {"simulator", "record"} or type(value["simulator"]) is not bool:
        raise ValueError
    entry = value["record"]
    if set(entry) != {"observation", "example", "origin", "caption", "display", "repeated"}:
        raise ValueError
    if (entry["origin"] not in ORIGINS or entry["example"] not in (*CASES, "Unclassified")
            or entry["display"] not in DISPLAY or entry["caption"] not in CAPTION
            or type(entry["repeated"]) is not bool):
        raise ValueError
    facts = entry["observation"]
    if set(facts) - {"platform"} != FLAGS | COUNTS | {"textSize"}:
        raise ValueError
    if facts.get("platform") not in (*PLATFORMS, None) or facts["textSize"] not in ("none", "short", "medium", "long"):
        raise ValueError
    if any(type(facts[k]) is not bool for k in FLAGS):
        raise ValueError
    if any(type(facts[k]) is not int or not 0 <= facts[k] <= 24 for k in COUNTS):
        raise ValueError
    return value["simulator"], entry


def analyze(folder):
    totals = Counter()
    repeats = Counter()
    controls = {source: Counter() for source in ("Pasted link", "Supplied media")}
    rows = {(p, c): Counter() for p in PLATFORMS for c in CASES}
    seen = set()
    if not folder.is_dir() or folder.is_symlink():
        raise ValueError
    for path in folder.glob("*.json"):
        key = UUID(path.stem)
        if key in seen:
            raise ValueError
        seen.add(key)
        simulator, item = load_record(path)
        origin = item["origin"]
        # Never infer the sending app from the domain in a URL. Keep controls,
        # unfinished comparisons and repeated links out of initial coverage.
        if simulator or origin == "Local test":
            totals["Local trials"] += 1
            continue
        obs = item["observation"]
        features = Counter(shares=1, text=int(obs["textSize"] != "none"),
                           images=int(obs["imageCount"] > 0), movies=int(obs["movieCount"] > 0),
                           audio=int(obs["audioCount"] > 0))
        if origin not in ORIGINS[:2] or item["example"] not in CASES:
            totals["Other or unclassified"] += 1
            if origin in controls:
                controls[origin].update(features)
            continue
        platform = origin.split()[0]
        contradicted = item["caption"] in ("Complete", "Partial") and obs["textSize"] == "none"
        needs_check = (contradicted or obs["incomplete"] or obs["multipleLinks"] or item["caption"] == "Not checked"
                       or item["display"] == "Not checked" or obs.get("platform", platform) != platform)
        category = "Not checked" if needs_check else item["caption"]
        if item["repeated"]:
            totals["Repeats"] += 1
            key = (platform, item["example"], item["display"])
            repeats[key, "attempts"] += 1
            repeats[key, category] += 1
            continue
        row = rows[platform, item["example"]]
        row.update(features)
        row["links"] += obs.get("platform") == platform
        row["needs_check"] += needs_check
        row["complete"] += item["caption"] == "Complete" and not needs_check
        row[item["display"], "attempts"] += 1
        row[item["display"], category] += 1
    return rows, totals, repeats, controls


def summarize(folder):
    rows, totals, _, _ = analyze(folder)
    return rows, totals


def report(folder):
    rows, totals, repeats, controls = analyze(folder)
    print("# Share check\n")
    print("Reported native shares by post type. Media counts describe offers. Confirm unique posts,")
    print("caption comparisons, permission and successful reads separately before deciding coverage.\n")
    print("| App | Post type | Attempts | Matching links | Text | Full captions | Images | Video | Audio | Check |")
    print("|---|---|---|---|---|---|---|---|---|---|")
    fields = "shares links text complete images movies audio needs_check".split()
    for (platform, sample), row in rows.items():
        print("|", " | ".join([platform, sample] + [str(row[field]) for field in fields]), "|")
    print("\n## Visible caption when sharing\n")
    print("| App | Caption view | Attempts | Complete | Partial | Missing | No original caption | Check |")
    print("|---|---|---|---|---|---|---|---|")
    for platform in PLATFORMS:
        for view in DISPLAY:
            values = [sum(rows[platform, sample][view, key] for sample in CASES)
                      for key in ("attempts", "Complete", "Partial", "Missing", "No original caption", "Not checked")]
            print("|", " | ".join([platform, view] + [str(value) for value in values]), "|")
    if repeats:
        print("\n## Repeated native shares\n")
        print("These observations do not add to initial coverage. Compare individual posts in the permission register.\n")
        print("| App | Post type | Caption view | Attempts | Complete | Partial | Missing | No original caption | Check |")
        print("|---|---|---|---|---|---|---|---|---|")
        for key in sorted({key for key, _ in repeats}):
            values = [repeats[key, label] for label in
                      ("attempts", "Complete", "Partial", "Missing", "No original caption", "Not checked")]
            print("|", " | ".join([*key] + [str(value) for value in values]), "|")
    print("\n## Separate controls on the device\n")
    print("| Source | Attempts | Text | Images | Video | Audio |")
    print("|---|---|---|---|---|---|")
    for source, counts in controls.items():
        print("|", " | ".join([source] + [str(counts[key]) for key in "shares text images movies audio".split()]), "|")
    print()
    for key in ("Local trials", "Other or unclassified", "Repeats"):
        print(f"- {key} excluded from initial coverage · {totals[key]}")
    print("\nTwo distinct authorized posts are required in each of the 12 rows. This report never authorizes access.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("folder", type=Path, help="Session subfolder containing observation files only")
    try:
        report(parser.parse_args().folder)
    except (ValueError, KeyError, TypeError, OSError, RecursionError):
        parser.exit(2, "The check folder is missing or contains an unexpected record. No report produced.\n")
