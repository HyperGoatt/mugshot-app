"""Tests for the public input importer. No network, real listings, or Arrow dependency."""
import json
from pathlib import Path
import sqlite3
import tempfile
import unittest
from unittest.mock import patch

if __package__:
    from . import import_overture as importer
else:
    import import_overture as importer


ADDRESS = dict(freeform="12 East Pine St, Unit 4", locality="Newton", region="US-SC", country="US")
ROW = dict(names={"primary": "Small Cup"}, addresses=[ADDRESS], basic_category="coffee_shop",
           operating_status="open", sources=[dict(dataset="meta", license="CDLA-Permissive-2.0")],
           bbox=dict(xmin=-79.94, ymin=32.65))


class ImportTests(unittest.TestCase):
    def test_extracts_address_with_suite_and_normalizes_state(self):
        self.assertEqual(importer.branch_for(ROW, country="us", state="sc"),
                         ("Small Cup", ADDRESS["freeform"], "Newton", "SC", "US", 32.65, -79.94))
        self.assertIsNone(importer.branch_for(ROW, state="OR"))
        self.assertIsNone(importer.branch_for(ROW, country="CA"))
        canada = dict(ROW, addresses=[dict(ADDRESS, country="CA", region="CA-BC")])
        self.assertIsNotNone(importer.branch_for(canada, country="CA"))
        self.assertIsNone(importer.branch_for(canada, state="SC"))

    def test_requires_single_complete_branch_and_valid_point(self):
        for addresses in [None, [], [ADDRESS, ADDRESS], [None], [dict(ADDRESS, region="CA-BC")],
                          [dict(ADDRESS, locality="")], [dict(ADDRESS, freeform="PO Box 4")],
                          [dict(ADDRESS, freeform="https://example.org/4")]]:
            self.assertIsNone(importer.branch_for(dict(ROW, addresses=addresses)))
        for point in [{}, dict(xmin=190, ymin=0), dict(xmin=0, ymin=0),
                      dict(xmin=1, ymin=float("nan")), dict(xmin=True, ymin=22)]:
            self.assertIsNone(importer.branch_for(dict(ROW, bbox=point)))

    def test_omitted_hours_status_is_eligible_only_with_a_public_food_business(self):
        shop = dict(ROW, operating_status=None, basic_category="casual_eatery",
                    names={"primary": "Maple Doughnuts"})
        self.assertIsNotNone(importer.branch_for(shop))
        self.assertIsNone(importer.branch_for(dict(shop, names={"primary": "Maple Tires"})))
        self.assertIsNone(importer.branch_for(dict(shop, operating_status="permanently_closed")))

    def test_open_status_and_category_or_name(self):
        for status in ("temporarily_closed", "permanently_closed", "unknown"):
            self.assertIsNone(importer.branch_for(dict(ROW, operating_status=status)))
        self.assertIsNone(importer.branch_for(dict(ROW, basic_category="bar")))
        for category in ("tea_room", "cafe", "bakery", "bubble_tea_shop"):
            self.assertIsNotNone(importer.branch_for(dict(ROW, basic_category=category)))
        for name in ("Elm Coffee", "Elm Cafe", "Elm Espresso", "Elm Roasters"):
            self.assertIsNotNone(importer.branch_for(dict(ROW, basic_category="bar", names={"primary": name})))

    def test_all_contributors_must_be_identified_and_licensed(self):
        for sources in [None, [], [None], [{}], [{"license": "CC0-1.0"}],
                        ROW["sources"] + [{"dataset": "x", "license": "unknown"}]]:
            self.assertIsNone(importer.branch_for(dict(ROW, sources=sources)))
        allowed = ROW["sources"] + [dict(dataset="Foursquare", license="Apache-2.0"),
                                    dict(dataset="AllThePlaces", license="CC0-1.0")]
        self.assertIsNotNone(importer.branch_for(dict(ROW, sources=allowed)))

    def test_abbreviated_notices_rejected(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp, "notices.json")
            path.write_text(json.dumps([dict(title="Overture Maps Places, Foursquare OS Places",
                                             body="Foursquare Labs, Apache License 2.0, CDLA 2.0")]))
            with self.assertRaises(ValueError):
                importer.load_notices(path)

    def test_schema_deduplication_and_no_overwrite(self):
        notices = [("Example", "Offline notice")]
        with tempfile.TemporaryDirectory() as tmp, patch.object(importer, "validate_notices"):
            out = Path(tmp, "cafes.sqlite")
            self.assertEqual(importer.build_database([ROW, ROW], notices, out), 1)
            db = sqlite3.connect(out)
            try:
                self.assertEqual(db.execute("PRAGMA user_version").fetchone(), (1,))
                self.assertEqual(db.execute("SELECT * FROM notices").fetchall(), notices)
                self.assertEqual(db.execute("SELECT * FROM branches").fetchall(), [importer.branch_for(ROW)])
                lat_lon = db.execute("SELECT name FROM pragma_index_info('branches_lat_lon')").fetchall()
                self.assertEqual(lat_lon, [("lat",), ("lon",)])
            finally:
                db.close()
            with self.assertRaises(FileExistsError):
                importer.build_database([], notices, out)

    def test_interrupted_import_does_not_publish_partial_output(self):
        def broken():
            yield ROW
            raise RuntimeError("broken source")

        with tempfile.TemporaryDirectory() as tmp, patch.object(importer, "validate_notices"):
            out = Path(tmp, "cafes.sqlite")
            with self.assertRaises(RuntimeError):
                importer.build_database(broken(), [("Example", "Offline notice")], out)
            self.assertFalse(out.exists())
