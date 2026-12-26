"""Run with python3 -B -m unittest discover -s qa/social-share."""
import contextlib
import io
import json
from pathlib import Path
import tempfile
import unittest
import uuid

import report


class ShareReportTests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.root = Path(folder.name)

    def record(self, simulator=False, observation=None, **overrides):
        facts = {key: False for key in report.FLAGS}
        facts.update({key: 0 for key in report.COUNTS})
        facts.update(platform="TikTok", url=True, textSize="short")
        facts.update(observation or {})
        entry = dict(origin="TikTok app", example="One cafe", display="Expanded",
                     caption="Complete", repeated=False, observation=facts)
        entry.update(overrides)
        path = self.root / (str(uuid.uuid4()) + ".json")
        path.write_text(json.dumps(dict(simulator=simulator, record=entry)))
        return path

    def test_only_reported_native_attempts_in_rows(self):
        self.record(simulator=True)
        self.record(origin="Local test")
        self.record(origin="Pasted link")
        self.record(origin="Unconfirmed")
        self.record(origin="Supplied media")
        self.record(repeated=True)
        self.record()
        rows, excluded = report.summarize(self.root)
        self.assertEqual(sum(row["shares"] for row in rows.values()), 1)
        self.assertEqual(rows["TikTok", "One cafe"]["complete"], 1)
        self.assertEqual(excluded, {"Local trials": 2, "Other or unclassified": 3, "Repeats": 1})

    def test_offers_and_interrupted_reads_never_prove_a_full_caption(self):
        self.record(observation=dict(imageCount=3, textSize="none", movieCount=1))
        self.record(observation=dict(incomplete=True))
        self.record(observation=dict(platform="Instagram"), display="Not checked", caption="Partial")
        rows, _ = report.summarize(self.root)
        row = rows["TikTok", "One cafe"]
        self.assertEqual(row["complete"], 0)
        self.assertEqual(row["needs_check"], 3)
        self.assertEqual(row["links"], 2)
        self.assertEqual(row["images"], 1)
        self.assertEqual(row["movies"], 1)

    def test_no_free_text_or_unknown_fields_are_accepted_or_printed(self):
        for extra in ({"textSize": "private"}, {"imageCount": True}, {"movieCount": 25},
                      {"source": "private"}, {"url": "private"}):
            path = self.record(observation=extra)
            with contextlib.redirect_stdout(io.StringIO()) as output, self.assertRaises(ValueError):
                report.report(self.root)
            self.assertEqual(output.getvalue(), "")
            path.unlink()

    def test_expanding_the_same_post_is_a_comparison_and_never_a_new_example(self):
        self.record(display="Collapsed", caption="Missing", observation={"textSize": "none"})
        self.record(display="Expanded", repeated=True)
        self.record(display="Expanded", repeated=True, simulator=True)
        self.record(origin="Pasted link", observation={"textSize": "none"})
        self.record(origin="Supplied media", observation={"movieCount": 1})
        rows, totals = report.summarize(self.root)
        self.assertEqual(rows["TikTok", "One cafe"]["shares"], 1)
        self.assertEqual(totals["Repeats"], 1)
        with contextlib.redirect_stdout(io.StringIO()) as output:
            report.report(self.root)
        summary = output.getvalue()
        self.assertIn("| TikTok | One cafe | Expanded | 1 | 1 | 0 | 0 |", summary)
        self.assertIn("| Pasted link | 1 | 0 | 0 | 0 | 0 |", summary)
        self.assertIn("| Supplied media | 1 | 1 | 0 | 1 | 0 |", summary)
        self.assertNotIn(str(self.root), summary)

    def test_display_summary_preserves_collapsed_and_expanded_comparisons(self):
        self.record(display="Collapsed", caption="Missing", observation={"textSize": "none"})
        self.record(display="Expanded")
        self.record(display="Expanded", simulator=True)
        with contextlib.redirect_stdout(io.StringIO()) as output:
            report.report(self.root)
        self.assertIn("| TikTok | Collapsed | 1 | 0 | 0 | 1 |", output.getvalue())
        self.assertIn("| TikTok | Expanded | 1 | 1 | 0 | 0 |", output.getvalue())
        self.assertNotIn(str(self.root), output.getvalue())
