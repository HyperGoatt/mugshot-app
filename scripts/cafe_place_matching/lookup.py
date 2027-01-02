#!/usr/bin/env python3
"""Request IDs only for independently sourced, public storefronts on stdin.

One name + full branch address and at most one official, branch-specific phone
search per row. No retries, redirects, next pages, or Place Details requests.
Pass the resulting JSON array to matching.py together with any local evidence.
"""
from collections import Counter
import http.client
import json
import os
import re
import ssl
import stat
import sys

if __package__:
    from .matching import PLACE_ID
else:
    from matching import PLACE_ID


def _credential(path):
    fd = os.open(path, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)
    with os.fdopen(fd, "rb") as stream:
        info = os.fstat(fd)
        if (not stat.S_ISREG(info.st_mode) or info.st_uid != os.geteuid()
                or stat.S_IMODE(info.st_mode) not in (0o400, 0o600)):
            raise ValueError("Use a private regular file owned by the caller")
        raw = stream.read(512)
    if not re.fullmatch(rb"[a-zA-Z0-9_-]{20,256}(?:\r?\n)?", raw):
        raise ValueError("Expected one credential")
    return raw.strip().decode("ascii")


def _validate(rows):
    if not isinstance(rows, list) or len(rows) > 124:
        raise ValueError("Expected at most 124 rows")
    required = {"key", "brand", "street", "city"}
    for row in rows:
        if not isinstance(row, dict) or set(row) - {"branch_phone"} != required:
            raise ValueError("Invalid row fields")
        if any(not isinstance(v, str) or not v.strip() or not v.isprintable() or len(v) > 300
               for v in row.values()):
            raise ValueError("Invalid field value")
        if not re.fullmatch(r"C[0-9]{3}", row["key"]) or not 1 <= int(row["key"][1:]) <= 124:
            raise ValueError("Expected an opaque row label")
        if "branch_phone" in row and not re.fullmatch(r"\+[1-9][0-9]{6,14}", row["branch_phone"]):
            raise ValueError("Expected E.164 phone format")


def _search(query, secret, connect, context):
    # https://developers.google.com/maps/documentation/places/web-service/text-search
    headers = {"Content-Type": "application/json", "X-Goog-Api-Key": secret,
               "X-Goog-FieldMask": "places.id,nextPageToken"}
    payload = json.dumps({"textQuery": query, "pageSize": 20}).encode()
    try:
        conn = connect("places.googleapis.com", timeout=12, context=context)
        try:
            conn.request("POST", "/v1/places:searchText", payload, headers)
            response = conn.getresponse()
            if response.status != 200:
                return [], True
            body = response.read(65537)
            if len(body) > 65536 or response.length:
                return [], True
        finally:
            conn.close()
        data = json.loads(body)
        if not isinstance(data, dict) or set(data) - {"places", "nextPageToken"}:
            return [], True
        places = data.get("places", [])
        if not isinstance(places, list) or len(places) > 20:
            return [], True
        ids = []
        for place in places:
            value = place.get("id") if isinstance(place, dict) else None
            if not isinstance(value, str) or not PLACE_ID.fullmatch(value) or value == secret:
                return [], True
            ids.append(value)
        return ids, "nextPageToken" in data
    except (OSError, http.client.HTTPException, ValueError, RecursionError):
        return [], True


def lookup(rows, key_file, *, connect=http.client.HTTPSConnection):
    _validate(rows)
    secret = _credential(key_file)
    context = ssl.create_default_context()
    counts = Counter(r.get("branch_phone") for r in rows)
    evidence = []
    for row in rows:
        query = ", ".join(row[k].strip() for k in ("brand", "street", "city"))
        ids, incomplete = _search(query, secret, connect, context)
        result = dict(key=row["key"], search_ids=ids, incomplete=incomplete)
        number = row.get("branch_phone")
        if number and counts[number] == 1:
            result["phone_ids"], failed = _search(number, secret, connect, context)
            result["incomplete"] |= failed
        elif number:
            result["incomplete"] = True
        evidence.append(result)
    return evidence


def main(args, source, *, connect=http.client.HTTPSConnection):
    if len(args) != 2 or args[0] != "--key-file":
        sys.exit("Usage: lookup.py --key-file PRIVATE_FILE < branches.json")
    try:
        result = lookup(json.load(source), args[1], connect=connect)
    except (OSError, ValueError, RecursionError):
        sys.exit("Invalid input or credential file. Check field names and file permissions.")
    print(json.dumps(result, indent=2))


if __name__ == "__main__":
    main(sys.argv[1:], sys.stdin)
