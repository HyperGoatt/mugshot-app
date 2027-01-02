"""Synthetic checks for the offline storefront review queue."""
import json
import subprocess
import sys
import unittest
from pathlib import Path

if __package__:
    from .matching import classify
else:
    from matching import classify


class MatchingTests(unittest.TestCase):
    def decide(self, **fields):
        return classify([dict(key="cafe", **fields)])[0]

    def test_no_result_and_unchecked_are_different(self):
        self.assertEqual(self.decide()["reason"], "no_evidence")
        result = self.decide(search_ids=[])
        self.assertEqual(result["status"], "no_match")
        self.assertEqual(result["reason"], "no_result")
        self.assertIsNone(result["google_id"])

    def test_a_stored_id_or_repeated_query_is_not_verification(self):
        for fields in (dict(legacy_id="A"), dict(url_ids=["A"]), dict(phone_ids=["A"]),
                       dict(legacy_id="A", search_ids=["A", "A"])):
            result = self.decide(**fields)
            self.assertEqual((result["status"], result["google_id"]), ("candidate", "A"))

    def test_unique_search_requires_independent_branch_evidence(self):
        for field in ("phone_ids", "url_ids"):
            result = self.decide(search_ids=["A"], **{field: ["A"]})
            self.assertEqual((result["status"], result["google_id"]), ("confident", "A"))

    def test_search_rank_does_not_pick_a_branch(self):
        choices = ["wrong", "right"]
        self.assertEqual(self.decide(search_ids=choices, phone_ids=["right"])["status"], "ambiguous")
        result = self.decide(search_ids=choices, reviewed_ids=["right"])
        self.assertEqual((result["status"], result["google_id"]), ("confident", "right"))

    def test_review_cannot_override_a_conflict(self):
        for fields in (dict(phone_ids=["B"]), dict(legacy_id="B"), dict(url_ids=["B"]),
                       dict(phone_ids=["A", "B"]), dict(url_ids=["A", "B"])):
            result = self.decide(search_ids=["A", "B"], reviewed_ids=["A"], **fields)
            self.assertEqual(result["status"], "ambiguous")
            self.assertIsNone(result["google_id"])
        self.assertEqual(self.decide(search_ids=["B"], reviewed_ids=["A"])["status"], "ambiguous")
        self.assertEqual(self.decide(reviewed_ids=["A", "B"])["status"], "ambiguous")

    def test_branch_phone_resolving_to_multiple_places_needs_recheck(self):
        result = self.decide(search_ids=["A"], phone_ids=["A", "B"])
        self.assertEqual(result["reason"], "multiple_phone_ids")
        self.assertIsNone(result["google_id"])

    def test_reused_number_cannot_confirm_chain_locations(self):
        rows = [dict(key=key, search_ids=[key], phone_ids=[key], branch_phone=number)
                for key, number in [("A", "+1 202 555 0100"), ("B", "(202) 555-0100")]]
        self.assertEqual([r["reason"] for r in classify(rows)], ["shared_phone"] * 2)

    def test_conflicting_claims_block_both_rows_in_either_order(self):
        rows = [dict(key="left", search_ids=["X", "Y"], reviewed_ids=["Y"]),
                dict(key="right", legacy_id="Y")]
        for order in (rows, rows[::-1]):
            results = classify(order)
            self.assertEqual([r["key"] for r in results], [r["key"] for r in order])
            self.assertTrue(all(r["status"] == "ambiguous" and not r["google_id"] for r in results))

    def test_duplicate_rows_survive_and_never_autoconfirm(self):
        row = dict(key="one", search_ids=["A"], phone_ids=["A"])
        self.assertEqual([r["reason"] for r in classify([row, row])], ["duplicate_key"] * 2)

    def test_incomplete_lookup_never_confirms(self):
        result = self.decide(search_ids=["A"], phone_ids=["A"], incomplete=True)
        self.assertEqual(result["status"], "ambiguous")
        self.assertIsNone(result["google_id"])

    def test_reject_malformed_inputs_without_echoing_them(self):
        for item in (None, {}, dict(key=" "), dict(key="one", search_ids="secret"),
                     dict(key="one", reviewed_ids=["secret?"]), dict(key="one", branch_phone=False)):
            with self.assertRaises(ValueError) as raised:
                classify([item])
            self.assertNotIn("secret", str(raised.exception))

    def test_cli_emits_only_decisions(self):
        tool = Path(__file__).with_name("matching.py")
        run = subprocess.run([sys.executable, "-B", str(tool)], check=True, capture_output=True, text=True,
                             input=json.dumps([dict(key="row", branch_phone="+12025550100", search_ids=["A"])]))
        decision = json.loads(run.stdout)[0]
        self.assertEqual(set(decision), {"key", "status", "google_id", "reason"})
        self.assertNotIn("5550100", run.stdout + run.stderr)


if __name__ == "__main__":
    unittest.main()
