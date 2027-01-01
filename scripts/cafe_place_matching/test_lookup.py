"""Hermetic Google protocol and privacy checks. No test connects to a network."""
import io
import json
import ssl
import tempfile
import unittest
from contextlib import redirect_stderr, redirect_stdout
from pathlib import Path
from unittest.mock import Mock

if __package__:
    from .lookup import main, lookup
    from .matching import classify
else:
    from lookup import main, lookup
    from matching import classify


ROW = dict(key="C001", brand="Oak Roastery", street="100 Grove St, Unit 3", city="Portland, OR")
PHONE = "+12025550111"
SECRET = "fake-" + "q" * 34
ONE = {"places": [{"id": "A"}]}


class LookupTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.path = Path(temp.name, "private")
        self.path.write_text(SECRET + "\n")
        self.path.chmod(0o600)
        self.connect = Mock()
        self.conn = self.connect.return_value
        self.response = self.conn.getresponse.return_value
        self.response.status = 200
        self.response.length = 0
        self.response.read.return_value = json.dumps(ONE).encode()

    def run_batch(self, *rows):
        return lookup(list(rows), self.path, connect=self.connect)

    def test_independent_queries_and_id_only_contract(self):
        rows = self.run_batch(dict(ROW, branch_phone=PHONE))
        self.assertEqual(classify(rows)[0]["status"], "confident")
        self.assertEqual(self.conn.request.call_count, 2)
        for call, query in zip(self.conn.request.call_args_list,
                               ["Oak Roastery, 100 Grove St, Unit 3, Portland, OR", PHONE]):
            method, path, data, headers = call.args
            self.assertEqual((method, path), ("POST", "/v1/places:searchText"))
            self.assertEqual(json.loads(data), {"textQuery": query, "pageSize": 20})
            self.assertEqual(headers["X-Goog-FieldMask"], "places.id,nextPageToken")
            self.assertEqual(headers["X-Goog-Api-Key"], SECRET)
        self.assertEqual(self.connect.call_args.args, ("places.googleapis.com",))
        ctx = self.connect.call_args.kwargs["context"]
        self.assertTrue(ctx.check_hostname)
        self.assertEqual(ctx.verify_mode, ssl.CERT_REQUIRED)

    def test_first_page_only_and_never_follow_redirects(self):
        self.response.read.return_value = json.dumps(dict(ONE, nextPageToken="opaque")).encode()
        self.assertTrue(self.run_batch(ROW)[0]["incomplete"])
        self.assertEqual(self.conn.request.call_count, 1)
        self.response.read.return_value = b"{}"
        self.response.length = 7
        self.assertTrue(self.run_batch(ROW)[0]["incomplete"])
        for status in (301, 307, 403, 429, 500):
            self.response.status = status
            self.assertTrue(self.run_batch(ROW)[0]["incomplete"])
        self.assertEqual(self.conn.request.call_count, 7)

    def test_provider_failures_are_distinct_from_no_results(self):
        self.response.read.return_value = b"{}"
        self.assertEqual(classify(self.run_batch(ROW))[0]["reason"], "no_result")
        for raw in (b"bad", b'{"error":"failure"}', b'{"places":[{}]}', b'{"places":[{"id":"a b"}]}',
                    b"[]", b"x" * 70000):
            self.response.read.return_value = raw
            self.assertTrue(self.run_batch(ROW)[0]["incomplete"])

    def test_cli_never_echoes_query_or_errors(self):
        self.conn.request.side_effect = [None, TimeoutError(SECRET + PHONE)]
        data = io.StringIO(json.dumps([dict(ROW, branch_phone=PHONE)]))
        out, err = io.StringIO(), io.StringIO()
        with redirect_stdout(out), redirect_stderr(err):
            main(["--key-file", str(self.path)], data, connect=self.connect)
        self.assertEqual(err.getvalue(), "")
        record = json.loads(out.getvalue())[0]
        self.assertEqual(record, dict(key="C001", search_ids=["A"], phone_ids=[], incomplete=True))
        self.assertEqual(classify([record])[0]["status"], "ambiguous")

    def test_validate_entire_batch_before_network(self):
        for bad in (dict(ROW, key="C125"), dict(ROW, key="C000"), dict(ROW, key="secret"),
                    dict(ROW, note="personal"), dict(ROW, street=" "), dict(ROW, branch_phone="12345"),
                    dict(ROW, branch_phone=None), dict(ROW, brand="header\nvalue")):
            with self.assertRaises(ValueError):
                self.run_batch(ROW, bad)
        with self.assertRaises(ValueError):
            self.run_batch(*([ROW] * 125))
        self.connect.assert_not_called()

    def test_private_regular_credential_file_only(self):
        alias = self.path.with_name("link")
        alias.symlink_to(self.path)
        with self.assertRaises((ValueError, OSError)):
            lookup([ROW], alias, connect=self.connect)
        self.path.chmod(0o640)
        with self.assertRaises(ValueError):
            self.run_batch(ROW)
        self.connect.assert_not_called()
        self.path.chmod(0o400)
        self.assertEqual(self.run_batch(ROW)[0]["search_ids"], ["A"])

    def test_shared_phone_never_qualifies(self):
        batch = self.run_batch(dict(ROW, branch_phone=PHONE), dict(ROW, key="C002", branch_phone=PHONE))
        self.assertTrue(all(row["incomplete"] for row in batch))
        self.assertEqual(self.conn.request.call_count, 2)

    def test_maximum_requests(self):
        self.run_batch(*(dict(ROW, key=f"C{i:03d}", branch_phone=f"+1202555{i:04d}")
                         for i in range(1, 125)))
        self.assertEqual(self.conn.request.call_count, 248)


if __name__ == "__main__":
    unittest.main()
