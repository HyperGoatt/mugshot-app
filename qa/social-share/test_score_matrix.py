"""Synthetic boundary cases for score_matrix. No observations of real posts."""
import json
import tempfile
import unittest
from pathlib import Path

import score_matrix as matrix


class ImportMatrixTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.input = Path(directory.name) / "observations.jsonl"

    def row(self, number=1, **changes):
        row = dict(case=number, platform="tiktok", cohort="heldout", category="cafe",
                   access="full", cafes=[1, 1], branches=[1, 1], amounts=[0, 0],
                   recipes=[0, 0], receipt_ms=500, preview_ms=5000,
                   false_saves=0, duplicate_writes=0, duplicate_charges=0, account_leaks=0)
        row.update(changes)
        return row

    def run_rows(self, rows):
        self.input.write_text("".join(json.dumps(row) + "\n" for row in rows))
        return matrix.score(self.input)

    def full_set(self):
        rows = []
        for (platform, category), count in matrix.HELDOUT.items():
            cafe = [1, 1] if category in ("cafe", "mixed") else [0, 0]
            recipe = [1, 1] if category in ("recipe", "mixed") else [0, 0]
            for _ in range(count):
                rows.append(self.row(len(rows) + 1, platform=platform or "tiktok",
                                     category=category, cafes=cafe, branches=cafe,
                                     recipes=recipe, amounts=recipe))
        runs = [self.row(1000 + i, platform=p, category=c, cohort="device", receipt_ms=1000)
                for i, (p, c) in enumerate(list(matrix.DEVICE) * 2)]
        return rows + runs + [dict(run, cohort="repeat", receipt_ms=500) for run in runs[:6]]

    def test_no_input_does_not_pass_and_repeats_do_not_fill_a_missing_cell(self):
        report, ok = self.run_rows([])
        self.assertFalse(ok)
        self.assertIn("INSUFFICIENT", report)
        rows = self.full_set()
        del rows[263]
        report, ok = self.run_rows(rows)
        self.assertFalse(ok)
        self.assertIn("23/24", report)
        self.assertIn("INSUFFICIENT", report)

    def test_thresholds_and_explicit_partial_coverage(self):
        rows = self.full_set()
        rows[0].update(access="partial", branches=[99, 100], cafes=[19, 20])
        rows[50].update(recipes=[9, 10], amounts=[49, 50])
        report, ok = self.run_rows(rows)
        self.assertTrue(ok, report)
        self.assertIn("240/240", report)
        self.assertIn("partial=1", report)
        self.assertIn("24/24", report)
        self.assertIn("5000 ms", report)
        rows[0].update(cafes=[0, 20])
        self.assertFalse(self.run_rows(rows)[1])

    def test_access_failures_and_nonreads_cannot_boost_precision_or_hide_false_saves(self):
        rows = self.full_set()
        for row in rows[:240]:
            row.update(access="unavailable", cafes=[0, 0], branches=[0, 0],
                       recipes=[0, 0], amounts=[0, 0], preview_ms=None)
        rows[0].update(access="unsupported", receipt_ms=None, false_saves=1)
        report, ok = self.run_rows(rows)
        self.assertFalse(ok)
        self.assertIn("unsupported=1", report)
        self.assertIn("unavailable=239", report)
        self.assertIn("false_saves=1", report)
        self.assertIn("INSUFFICIENT", report)

    def test_misses_count_as_slow_and_safety_events_always_fail(self):
        for field in matrix.SAFETY:
            rows = self.full_set()
            rows[-1][field] = 1
            self.assertFalse(self.run_rows(rows)[1])
        rows = self.full_set()
        rows[-1]["receipt_ms"] = 501
        self.assertFalse(self.run_rows(rows)[1])
        rows = self.full_set()
        rows[240]["receipt_ms"] = None
        rows[241]["receipt_ms"] = 1001
        self.assertFalse(self.run_rows(rows)[1])
        rows = self.full_set()
        for row in rows[240:264]:
            row["preview_ms"] = None
        self.assertFalse(self.run_rows(rows)[1])

    def test_strict_schema_and_unique_codes(self):
        for changes in (dict(url="secret"), dict(case=True), dict(receipt_ms=1.25),
                        dict(amounts=[2, 1]), dict(access="unavailable"), dict(platform="other"),
                        dict(cafes=[0, 0]), dict(account_leaks=-1), dict(category="negative")):
            with self.subTest(fields=tuple(changes)), self.assertRaises(ValueError):
                self.run_rows([self.row(**changes)])
        with self.assertRaises(ValueError):
            self.run_rows([self.row(), self.row()])
        with self.assertRaises(ValueError):
            self.run_rows([self.row(cohort="repeat", category="single_cafe")])
        self.input.write_text(json.dumps(self.row())[:-1] + ', "case":2}\n')
        with self.assertRaises(ValueError):
            matrix.score(self.input)
