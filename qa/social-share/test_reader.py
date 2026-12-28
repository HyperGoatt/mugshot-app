"""Hermetic checks. No creator links or requests to the platforms."""
import concurrent.futures
import base64
import json
import pathlib
import tempfile
import threading
import time
import unittest
import uuid
from unittest import mock

import reader
import pair_device


IG = {"source": "https://www.instagram.com/reels/fixture/",
      "canonical": "https://www.instagram.com/guide/reel/fixture/"}
TT = {"source": "https://www.tiktok.com/t/shortCode/",
      "canonical": "https://www.tiktok.com/@guide/video/42"}


class ReaderTests(unittest.TestCase):
    def test_verified_caption_keeps_the_unmodified_video_evidence(self):
        movie = {"frames": [{"position": 1, "text": "Steam"}], "speech": "A tip.", "partial": False}
        self.assertEqual(reader.for_review("Cafe: Harbor Leaf, Boston", movie), movie)

    def test_captionless_subtitles_and_equipment_are_not_ingredients(self):
        frames = [{"position": 2, "text": "Homemade hazelnut lattes\n(recipe in caption)"},
                  {"position": 8, "text": "AUTO\nHOT WATER\nSTEAM\nCLEAN\nLOCK"},
                  {"position": 9, "text": "A pinch of salt"}]
        for caption in ["", "   ", "#coffee #latte"]:
            result = reader.for_review(caption, dict(frames=frames, speech="I love the latte here.", partial=False))
            self.assertTrue(result["partial"])
            self.assertEqual((result["speech"], result["frames"]), ("", []))
        cards = [dict(position=2, text="Cafe: Morning House, Columbus"),
                 dict(position=6, text="Recipe: Orchard Tea\n120 ml tea\n10 ml honey\nStir well.")]
        result = reader.for_review("", dict(frames=frames + cards, speech="", partial=False))
        self.assertEqual(result["frames"], cards)
        self.assertTrue(result["partial"])

    def test_captionless_speech_needs_an_explicit_title_and_multiple_measurements(self):
        intro = "Welcome back. Today we make a cinnamon oat latte. "
        recipe = "Start with a double shot of espresso. Pour in five ounces of oat milk. Add a pinch of salt."
        def draft(text):
            result = reader.for_review("", dict(frames=[], speech=text, partial=False))
            self.assertTrue(result["partial"])
            return result["speech"]
        self.assertEqual(draft(intro + recipe).splitlines()[:4],
                         ["Recipe: cinnamon oat latte", "2 shots espresso", "5 ounces oat milk", "1 pinch salt"])
        self.assertEqual(draft(intro + "I never order this elsewhere. " + recipe +
                               " It's okay if you don't have a frother."), draft(intro + recipe))
        for text in [recipe, intro + "Add a pinch of salt.", intro + "It is delicious.",
                     intro + "Don't add one cup of sugar. Add one cup of water.",
                     intro + "Skip one cup of sugar and one cup of water.",
                     intro + "Add one cup of water or one cup of milk.",
                     intro + "Add one or two cups of sugar. Pour in one cup of milk.",
                     intro + "Add 1.5 cups of milk. Add 2 cups of milk.",
                     intro + recipe + " Let's make a second tea."]:
            self.assertEqual(draft(text), "")

    def test_captionless_roundup_keeps_only_explicit_places_for_review(self):
        text = ("These are my favorite coffee shops. Of course, Little Harbor Coffee also made the list. "
                "I love their cold brew. Try the cookie. Follow me.")
        result = reader.for_review("", dict(frames=[], speech=text, partial=False))
        self.assertEqual(result["speech"], "Cafe: Little Harbor Coffee")
        self.assertTrue(result["partial"])

    def test_a_spoken_batch_needs_a_clear_scope_and_preserves_optional_ingredients(self):
        text = ("Let's make two iced lattes with my homemade orange syrup at home. "
                "Use one cup of water and one cup of sugar. Let it simmer five minutes. "
                "Once cool, add one teaspoon of orange extract. This part is optional, add one pinch of salt.")
        result = reader.for_review("", dict(frames=[dict(position=0, text="Iced Lattes\n(homemade syrup)")],
                                             speech=text, partial=False))
        self.assertTrue(result["partial"])
        self.assertEqual(result["speech"].splitlines()[:5], ["Recipe: orange syrup", "1 cup water",
                         "1 cup sugar", "1 teaspoon orange extract", "1 pinch salt (optional)"])
        self.assertNotIn("Iced Lattes", result["speech"])

    def test_shared_cache_accepts_only_requested_slots_and_no_supplied_input(self):
        session = uuid.uuid4()
        transport = reader.Exchange(session, device=str(uuid.uuid4()))
        self.assertEqual(transport.folder, "Library/Caches/MugshotReader-" + str(session).upper())
        self.assertEqual(transport.requests({"ready", "not-a-slot.ask", "0-../../.ask"}, 2), set())
        r = str(uuid.uuid4()).upper()
        names = {"ready", "0-" + r + ".ask", "3-" + r + ".ask", "1-" + r + ".txt", "1-" + r + ".ask/../"}
        self.assertEqual(transport.requests(names, 2), {(0, r)})
        self.assertFalse(transport.requests(names - {"ready"}, 2))
        for bad in ["1-result.box/../../../", "/tmp/x", "secret", "0-../.failed"]:
            with self.assertRaises(ValueError):
                transport.put(bad, bytes(64))

    def test_response_transfer_stays_inside_the_development_cache(self):
        device = str(uuid.uuid4())
        session = uuid.uuid4()
        transport = reader.Exchange(session, device=device)
        msg = bytes(64)

        def fake(command, **kwargs):
            self.assertEqual(command[:5], ["xcrun", "devicectl", "device", "copy", "to"])
            self.assertEqual(command[command.index("--domain-type") + 1], "appGroupDataContainer")
            self.assertEqual(command[command.index("--domain-identifier") + 1], "group.co.mugshot.app.candlewood")
            self.assertEqual(command[command.index("--destination") + 1], transport.folder + "/0-result.box")
            self.assertEqual(pathlib.Path(command[command.index("--source") + 1]).read_bytes(), msg)
            return mock.Mock(returncode=0)

        with mock.patch.object(reader.subprocess, "run", side_effect=fake) as call:
            transport.put("0-result.box", msg)
            self.assertEqual(call.call_count, 1)

    def test_one_marker_starts_one_read_and_a_failed_copy_retries_only_the_delivery(self):
        session = uuid.uuid4()
        marker = str(uuid.uuid4()).upper()
        seen = []
        info = dict(TT, key=base64.b64encode(bytes(32)).decode())
        store = reader.Exchange(session, device=str(uuid.uuid4()))
        with tempfile.TemporaryDirectory() as root, concurrent.futures.ThreadPoolExecutor() as pool:
            def fetch(item, folder, publish):
                seen.append(item)
                return {"state": "ready", "caption": "original", "sampled": 1}
            job = reader.Job(reader.grant(TT), pool, fetch, root)
            worker = reader.Service(store, [job], [info], "vision")
            worker.step({"ready"})
            self.assertFalse(seen)
            names = {"ready", "0-" + marker + ".ask"}
            with mock.patch.object(reader, "seal", return_value=b"sealed"), \
                 mock.patch.object(store, "put", side_effect=[OSError(), None]) as deliver:
                worker.step(names)
                job.future.result(timeout=4)
                for _ in range(4):
                    worker.step(names)
                self.assertEqual(deliver.call_count, 2)
                self.assertEqual(deliver.call_args.args, ("0-result.box", b"sealed"))
                self.assertEqual(len(seen), 1)
                self.assertTrue(worker.complete)

    def test_retry_after_a_locked_launch_verifies_existing_file_without_another_transfer(self):
        nonce = uuid.uuid4()
        with tempfile.TemporaryDirectory() as directory:
            source = pathlib.Path(directory) / "session.pair"
            source.write_text(json.dumps(dict(session=str(uuid.uuid4()), posts=[TT], expires=time.time() + 60)))
            source.chmod(0o600)
            calls = []
            staged = None

            def device(command, **options):
                nonlocal staged
                action = tuple(command[3:5])
                calls.append(action)
                status = command[command.index("--json-output") + 1]
                reply = {}
                if action == ("info", "apps"):
                    reply = {"apps": [dict(bundleIdentifier=pair_device.DEV, builtByDeveloper=True, bundleVersion="42")]}
                elif action == ("copy", "to"):
                    self.assertEqual(command[-1], pair_device.destination(nonce))
                    staged = pathlib.Path(command[-3]).read_bytes()
                elif action == ("copy", "from"):
                    self.assertEqual(command[-3], pair_device.destination(nonce))
                    pathlib.Path(command[-1]).write_bytes(staged)
                elif action == ("process", "launch"):
                    self.assertEqual(command[-1], "--connect-social-reader=" + str(nonce).upper())
                    if calls.count(action) == 1:
                        return mock.Mock(returncode=1, stderr=b"Device is locked")
                else:
                    self.fail("Unexpected developer operation")
                status.write_text(json.dumps({"result": reply}))
                return mock.Mock(returncode=0)

            with mock.patch.object(pair_device.subprocess, "run", side_effect=device), \
                 mock.patch.object(pair_device, "uuid4", return_value=nonce), mock.patch("builtins.print"):
                with self.assertRaisesRegex(ValueError, "--resume " + str(nonce).upper()):
                    pair_device.install(str(uuid.UUID(int=1)), source)
                pair_device.install(str(uuid.UUID(int=1)), source, nonce)
                staged = b"changed"
                with self.assertRaisesRegex(ValueError, "did not verify"):
                    pair_device.install(str(uuid.UUID(int=1)), source, nonce)
            self.assertEqual(calls.count(("copy", "to")), 1)
            self.assertEqual(calls.count(("copy", "from")), 3)
            self.assertEqual(calls.count(("process", "launch")), 2)

    def test_video_and_reel2trip_audio_use_the_same_bounded_pass(self):
        with tempfile.TemporaryDirectory() as root:
            folder = pathlib.Path(root)
            movie = folder / "input.mp4"
            calls = []

            def fake(*args, timeout):
                calls.append(args)
                if args[0] == "ffprobe":
                    return b'{"format":{"duration":"1.6"},"streams":[{"codec_type":"video","width":640,"height":320},{"codec_type":"audio"}]}'
                if args[0] == "ffmpeg":
                    (folder / "frame001.jpg").touch()
                    return b""
                if args[0] == "whisper-cli":
                    return b"Let it cool before adding the extract."
                self.assertEqual(args[0], "frame-reader")
                return b'["stir"]'

            with mock.patch.object(reader, "command", side_effect=fake):
                result = reader.evidence(movie, folder, "model", "frame-reader")
            self.assertFalse(result["partial"])
            self.assertEqual(result["sampled"], 1)
            self.assertEqual(result["speech"], "Let it cool before adding the extract.")
            [codec] = [c for c in calls if c[0] == "ffmpeg"]
            [asr] = [c for c in calls if c[0] == "whisper-cli"]
            self.assertEqual(codec[codec.index("-i") + 1], movie)
            self.assertEqual(codec[-10:], ("-t", "120", "-vn", "-ar", "16000", "-ac", "1",
                                          "-b:a", "64k", folder / "audio.mp3"))
            self.assertEqual(asr[asr.index("-f") + 1], codec[-1])

    def test_device_handoff_cannot_choose_an_owner_or_an_arbitrary_path(self):
        nonce = uuid.uuid4()
        self.assertEqual(pair_device.destination(nonce), f"Library/Caches/MugshotReader-{str(nonce).upper()}.pair")
        self.assertEqual(pair_device.DOMAIN[-1], "co.mugshot.app.dev")
        for wrong in ("", "users", "guest", "guest/../other", "user.x", str(nonce)):
            with self.assertRaises(ValueError):
                pair_device.destination(wrong)

    def test_bounds(self):
        self.assertEqual(reader.grant(TT).post_id, "42")
        self.assertEqual(reader.grant(IG).creator, "guide")
        for bad in (
            dict(IG, source=TT["source"]), dict(IG, canonical=IG["canonical"].replace("fixture", "Fixture")),
            dict(IG, source=IG["source"].replace("reels", "p")),
            dict(IG, source=IG["source"] + "?tracking=1"), dict(TT, source="file:///tmp/video"),
            dict(TT, canonical="https://www.tiktok.com.evil.test/@guide/video/42"),
            dict(TT, canonical="https://user:pw@www.tiktok.com/@guide/video/42"),
            dict(TT, source=TT["canonical"].replace("42", "41")), dict(TT, caption="No supplied text")
        ):
            with self.assertRaises(ValueError):
                reader.grant(bad)

    def test_metadata_must_match_the_authorized_creator_and_post(self):
        allowed = reader.grant(TT)
        metadata = {"extractor_key": "TikTok", "id": "42", "uploader": "guide",
                    "description": "Cold brew", "duration": 60}
        self.assertTrue(allowed.matches(metadata))
        for override in ({"extractor_key": "Instagram"}, {"id": "43"}, {"uploader": "other", "channel": "guide"},
                         {"duration": 121}, {"duration": float("nan")}, {"_type": "playlist"}, {"entries": []}):
            self.assertFalse(allowed.matches(metadata | override))

    def test_concurrent_reads_share_one_job_and_do_not_keep_raw_media(self):
        with tempfile.TemporaryDirectory() as directory:
            entered, release = threading.Event(), threading.Event()
            calls = []

            def fake(grant, folder, publish):
                calls.append(1)
                (folder / "clip.mp4").write_bytes(b"not a movie")
                publish({"caption": "Tea", "state": "caption"})
                entered.set()
                release.wait(5)
                return {"state": "ready", "caption": "Tea", "frames": [], "speech": ""}

            with concurrent.futures.ThreadPoolExecutor(2) as pool:
                job = reader.Job(reader.grant(TT), pool, fake, directory)
                self.assertEqual(job.read()["state"], "reading")
                self.assertTrue(entered.wait(5))
                for _ in range(5):
                    self.assertEqual(job.read()["caption"], "Tea")
                release.set()
                job.future.result(timeout=4)
                self.assertEqual(job.read()["state"], "ready")
                self.assertEqual(len(calls), 1)
                self.assertEqual(list(pathlib.Path(directory).iterdir()), [])

    def test_a_verified_caption_survives_an_unavailable_movie_for_review(self):
        def interrupted(grant, folder, publish):
            publish({"state": "caption", "caption": "Honey syrup"})
            raise OSError("This message must stay on the Mac")

        with tempfile.TemporaryDirectory() as directory, concurrent.futures.ThreadPoolExecutor(1) as pool:
            job = reader.Job(reader.grant(TT), pool, interrupted, directory)
            job.read()
            job.future.result(timeout=3)
            self.assertEqual(job.read(), {"state": "caption", "caption": "Honey syrup", "partial": True})

    def test_a_failed_request_has_a_cooldown_and_can_recover(self):
        calls = []

        def flaky(grant, folder, publish):
            calls.append(1)
            if len(calls) == 1:
                raise ValueError("never send this exception to the app")
            return {"state": "ready", "caption": "Recovered"}

        with tempfile.TemporaryDirectory() as directory, concurrent.futures.ThreadPoolExecutor(1) as pool:
            job = reader.Job(reader.grant(IG), pool, flaky, directory)
            job.read()
            job.future.result(timeout=4)
            self.assertEqual(job.read(), {"state": "unavailable"})
            job.retry_at = time.monotonic() - 1
            job.read()
            job.future.result(timeout=4)
            self.assertEqual(job.read()["caption"], "Recovered")

    def test_evidence_limits(self):
        self.assertNotIn("someone@example.test", reader.clean("Mail someone@example.test", 100))
        self.assertNotIn("https", reader.clean("See https://example.test/id", 100))
        self.assertLessEqual(len(reader.clean("🍎" * 550, 60).encode()), 60)

    def test_configuration_rejects_unknown_or_repeated_grants(self):
        self.assertEqual(len(reader.load_grants(json.dumps([TT, IG]))), 2)
        for posts in [[], [TT, TT], [IG, dict(IG, source=IG["source"].replace("reels", "reel"))],
                      [dict(TT, media="/tmp/clip")], {"posts": [TT]}]:
            with self.assertRaises(ValueError):
                reader.load_grants(json.dumps(posts))


if __name__ == "__main__":
    unittest.main()
