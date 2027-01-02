#!/usr/bin/env python3
"""Build a local SQLite input index from Overture Places 2026-12-16.0 Parquet.

Install pyarrow for this CLI. Supply the local source files, --output NEW.sqlite,
--notices notices.json and optionally --country US or --state SC. Notices must
include the Overture attribution, full CDLA Permissive 2.0 and Apache 2.0 texts,
and Foursquare OS Places notice. Review attribution for each release before use.
This importer has no network client and stores no provider-to-provider links.
"""
import argparse
import hashlib
import json
import math
import os
from pathlib import Path
import re
import sqlite3
import tempfile
import unicodedata


LICENSES = {"CDLA-Permissive-2.0", "CC0-1.0", "Apache-2.0"}
CATEGORIES = {"cafe", "coffee_shop", "coffee_roastery", "bakery", "tea", "tea_house",
              "tea_room", "tea_shop", "bubble_tea", "bubble_tea_shop", "donut_shop", "bagel_shop"}
COFFEE = re.compile(r"\b(?:coffee\w*|cafes?|doughnuts?|donuts?|caffe|koffee|matcha|espresso\w*|roast\w*)\b", re.I)
COLUMNS = ["names.primary", "bbox.xmin", "bbox.ymin", "basic_category",
           "addresses.list.element.freeform", "addresses.list.element.locality",
           "addresses.list.element.region", "addresses.list.element.country",
           "operating_status", "sources.list.element.dataset", "sources.list.element.license"]


def clean(value):
    if not isinstance(value, str) or len(value) > 240:
        return ""
    if any(unicodedata.category(c) in ("Cc", "Cf", "Cs") for c in value):
        return ""
    if re.search(r"://|www\.|@", value, re.I):
        return ""
    return " ".join(value.split())


def branch_for(row, *, country=None, state=None):
    """Return one public storefront or None. Coordinates are latitude first."""
    # A missing status isn't evidence of closure. Google presents current
    # availability on its own card, never from the local matching data.
    if not isinstance(row, dict) or row.get("operating_status") not in (None, "open"):
        return None
    names = row.get("names")
    name = clean(names.get("primary")) if isinstance(names, dict) else ""
    if not name or not any(c.isalpha() for c in name):
        return None
    category = row.get("basic_category")
    if not isinstance(category, str) or category not in CATEGORIES:
        folded = "".join(c for c in unicodedata.normalize("NFD", name) if not unicodedata.combining(c))
        if not COFFEE.search(folded):
            return None
    sources = row.get("sources")
    if not isinstance(sources, list) or not sources:
        return None
    for source in sources:
        if not isinstance(source, dict) or not clean(source.get("dataset")):
            return None
        license_id = source.get("license")
        if not isinstance(license_id, str) or license_id not in LICENSES:
            return None
    addresses = row.get("addresses")
    if not isinstance(addresses, list) or len(addresses) != 1 or not isinstance(addresses[0], dict):
        return None
    street, city, region, code = (clean(addresses[0].get(k)) for k in
                                  ("freeform", "locality", "region", "country"))
    code = code.upper()
    region = region.upper().removeprefix(code + "-")
    if not re.fullmatch("[A-Z]{2}", code) or not re.fullmatch("[A-Z0-9]{1,3}", region):
        return None
    if country and code != country.upper():
        return None
    if state and (code != "US" or region != state.upper().removeprefix("US-")):
        return None
    if not city or not any(c.isalpha() for c in city) or not any(c.isalpha() for c in street):
        return None
    if re.search(r"\bP\.?\s*O\.?\s*Box\b", street, re.I):
        return None
    if code == "US" and (not re.fullmatch("[A-Z]{2}", region) or not any(c.isdigit() for c in street)):
        return None
    point = row.get("bbox")
    if not isinstance(point, dict):
        return None
    lat, lon = point.get("ymin"), point.get("xmin")
    if not all(type(c) in (int, float) and math.isfinite(c) for c in (lat, lon)):
        return None
    if not (-90 <= lat <= 90 and -180 <= lon <= 180) or (lat == 0 and lon == 0):
        return None
    return name, street, city, region, code, lat, lon


# Pins match the complete CDLA-Permissive-2.0 and ASF LICENSE-2.0.txt texts
# after collapsing whitespace. Descriptions and links may surround each text.
LICENSE_TEXTS = [
    ("Community Data License Agreement - Permissive - Version 2.0", 2336,
     "5eea30f5d846a77d2bbd93072bb5c1344b2eff8ff1b01aebaa401b7378b28de4"),
    ("Apache License Version 2.0, January 2004", 10221,
     "0ffddef9e48f8a09aed5caf2d44f7ba1c1be2d9b8e0a6f693b1635b2d5566645"),
]


def validate_notices(notices):
    for title, body in notices:
        if not all(isinstance(v, str) and v.strip() and "\x00" not in v for v in (title, body)):
            raise ValueError("Each notice needs a nonempty title and body.")
    text = " ".join(" ".join(t + " " + b for t, b in notices).split())
    for required in ("Overture Maps", "Places", "Foursquare Labs", "Foursquare OS Places"):
        if required.casefold() not in text.casefold():
            raise ValueError("Missing attribution for " + required)
    for heading, length, digest in LICENSE_TEXTS:
        if not any(hashlib.sha256(text[m.start():m.start() + length].encode()).hexdigest() == digest
                   for m in re.finditer(re.escape(heading), text)):
            raise ValueError("Include the complete license text for " + heading)


def load_notices(path):
    entries = json.loads(Path(path).read_text(encoding="utf-8"))
    if not isinstance(entries, list) or not all(isinstance(item, dict) for item in entries):
        raise ValueError("Expected a JSON array of notice objects.")
    notices = [(item.get("title"), item.get("body")) for item in entries]
    validate_notices(notices)
    return notices


def parquet_rows(paths):
    import pyarrow.parquet as pq
    for path in paths:
        with Path(path).open("rb") as source:
            parquet = pq.ParquetFile(source)
            missing = set(COLUMNS) - {parquet.schema.column(i).path for i in range(len(parquet.schema))}
            if missing:
                raise ValueError("Missing Overture columns: " + ", ".join(sorted(missing)))
            for batch in parquet.iter_batches(batch_size=8192, columns=COLUMNS):
                yield from batch.to_pylist()


def build_database(rows, notices, output, *, country=None, state=None):
    """Publish the completed database without overwriting any existing file."""
    output = Path(output)
    if output.exists():
        raise FileExistsError(output)
    validate_notices(notices)
    branches = (branch_for(r, country=country, state=state) for r in rows)
    with tempfile.TemporaryDirectory(dir=output.parent) as tmp:
        source = Path(tmp, "branches.sqlite")
        db = sqlite3.connect(source)
        try:
            db.executescript("""
                PRAGMA user_version=1;
                CREATE TABLE branches(name TEXT,street TEXT,city TEXT,region TEXT,
                                      country TEXT,lat REAL,lon REAL);
                CREATE TABLE notices(title TEXT, body TEXT);
                CREATE TEMP TABLE inputs(name,street,city,region,country,lat,lon);
            """)
            db.executemany("INSERT INTO notices VALUES(?,?)", notices)
            db.executemany("INSERT INTO inputs VALUES(?,?,?,?,?,?,?)", (b for b in branches if b))
            db.execute("INSERT INTO branches SELECT DISTINCT * FROM inputs ORDER BY lat,lon,name")
            db.execute("CREATE INDEX branches_lat_lon ON branches(lat,lon)")
            count = db.execute("SELECT COUNT(*) FROM branches").fetchone()[0]
            if not count:
                raise ValueError("No eligible branches. Check the source and regional filters.")
            db.commit()
        finally:
            db.close()
        os.link(source, output)
    return count


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("inputs", nargs="+", type=Path)
    parser.add_argument("--country", type=str.upper)
    parser.add_argument("--state", type=str.upper, help="US postal abbreviation, such as SC")
    parser.add_argument("--notices", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    if args.state and args.country not in (None, "US"):
        parser.error("--state is available only for US addresses")
    try:
        count = build_database(parquet_rows(args.inputs), load_notices(args.notices), args.output,
                               country=args.country, state=args.state)
    except (ImportError, OSError, ValueError, sqlite3.Error) as exc:
        parser.error(str(exc))
    print(f"Wrote {count} distinct branches.")


if __name__ == "__main__":
    main()
