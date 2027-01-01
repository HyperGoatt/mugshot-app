#!/usr/bin/env python3
"""Classify a complete cafe batch on stdin and print decisions without writing links.

Each row has an opaque key. Supply optional search_ids for the business name and
full branch address, phone_ids for a branch-specific official phone, url_ids
for an exact Google listing linked by that branch, and legacy_id for an old ID.
Pass branch_phone to catch numbers shared between rows. Only put a result in
reviewed_ids after an independent check of name, street, suite and location.
Set incomplete to true on a query error or truncated response. Results are
recommendations for review. The caller remains responsible for sourcing data.
"""
from collections import Counter
import json
import re
import sys


SOURCES = ("search_ids", "phone_ids", "url_ids", "reviewed_ids")
PLACE_ID = re.compile(r"[a-zA-Z0-9_-]{1,512}")


def _parse(row):
    if not isinstance(row, dict) or not isinstance(row.get("key"), str) or not row["key"].strip():
        raise ValueError("Missing cafe key")
    if not isinstance(row.get("incomplete", False), bool):
        raise ValueError("Expected a boolean for incomplete")
    number = row.get("branch_phone")
    if number is not None:
        if not isinstance(number, str) or not re.fullmatch(r"[+()0-9. -]+", number):
            raise ValueError("Invalid branch phone")
        number = re.sub(r"[^0-9]", "", number)
        if not 7 <= len(number) <= 15:
            raise ValueError("Invalid branch phone")
        if len(number) == 11 and number.startswith("1"):
            number = number[1:]

    ids = {}
    for field in SOURCES + ("legacy_id",):
        values = row.get(field, [])
        if field == "legacy_id":
            values = [row[field]] if row.get(field) is not None else []
        if not isinstance(values, list) or any(
            not isinstance(value, str) or not PLACE_ID.fullmatch(value) for value in values
        ):
            raise ValueError(f"Invalid place ID input for {field}")
        ids[field] = set(values)
    return number, ids


def _decide(row, number, ids, keys, numbers, claims):
    if keys[row["key"]] > 1:
        return "ambiguous", None, "duplicate_key"
    if row.get("incomplete"):
        return "ambiguous", None, "incomplete"
    for field in ("phone_ids", "url_ids", "reviewed_ids"):
        if len(ids[field]) > 1:
            return "ambiguous", None, "multiple_" + field
    if ids["phone_ids"] and number and numbers[number] > 1:
        return "ambiguous", None, "shared_phone"

    search = ids["search_ids"]
    reviewed = ids["reviewed_ids"]
    if len(search) > 1 and not reviewed:
        return "ambiguous", None, "multiple_search_ids"
    if reviewed and search and not reviewed.issubset(search):
        return "ambiguous", None, "review_conflict"
    choices = (reviewed or search) | ids["phone_ids"] | ids["url_ids"] | ids["legacy_id"]
    if not choices:
        reason = "no_result" if any(field in row for field in SOURCES) else "no_evidence"
        return "no_match", None, reason
    if len(choices) > 1:
        return "ambiguous", None, "conflicting_ids"
    place_id, = choices
    if claims[place_id] > 1:
        return "ambiguous", None, "duplicate_id"
    if reviewed:
        return "confident", place_id, "independent_review"
    if search and (ids["phone_ids"] or ids["url_ids"]):
        return "confident", place_id, "branch_phone" if ids["phone_ids"] else "branch_url"
    return "candidate", place_id, "needs_corroboration"


def classify(rows):
    """Preserve input order and all duplicates. Never resolve a collision by rank."""
    if not isinstance(rows, list):
        raise ValueError("Expected a JSON array")
    parsed = [_parse(row) for row in rows]
    keys = Counter(row["key"] for row in rows)
    numbers = Counter(number for number, _ in parsed if number)
    # Count each possible ID once per row, including unresolved conflicting evidence.
    claims = Counter()
    for _, ids in parsed:
        claims.update(set().union(*ids.values()))

    results = []
    for row, (number, ids) in zip(rows, parsed):
        status, google_id, reason = _decide(row, number, ids, keys, numbers, claims)
        results.append(dict(key=row["key"], status=status, google_id=google_id, reason=reason))
    return results


if __name__ == "__main__":
    try:
        print(json.dumps(classify(json.load(sys.stdin)), indent=2))
    except ValueError as error:
        sys.exit(f"Invalid cafe batch. {error}")
