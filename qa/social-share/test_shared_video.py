"""No live network or device. Exercise the explicit public-video test separately."""
import base64
import concurrent.futures
import hashlib
import hmac
import tempfile
import unittest
import uuid
from pathlib import Path
from unittest import mock

import reader
import shared_video
import pair_device


IG = "https://www.instagram.com/reel/Fresh-1"
TT = "https://www.tiktok.com/@finder/video/123"
SHORT = "https://www.tiktok.com/t/New"
IG_INFO = dict(extractor_key="Instagram", channel="guide", id="Fresh-1", duration=14.5)
TT_INFO = dict(extractor_key="TikTok", uploader="finder", id="123", duration=17)


class SharedVideoTests(unittest.TestCase):
    def test_only_normalized_https_video_links_may_start_a_read(self):
        for invalid in (
            "https://www.instagram.com/p/Still", "https://www.instagram.com/share/p/Still",
            "https://www.instagram.com/reels/Fresh-1", "https://www.instagram.com/stories/guide/5",
            "https://www.instagram.com/guide", "https://example.test/reel/Fresh-1",
            "https://www.tiktok.com/@finder/photo/123", "https://www.tiktok.com/@finder/live",
            "https://www.tiktok.com.evil.test/@finder/video/123", "https://www.tiktok.com:443/t/New",
            "https://user@www.instagram.com/reel/Shot", "https://www.tiktok.com/t/%2e%2e",
            "http://www.tiktok.com/t/New", "file:///tmp/input", TT + "?q=tracking", IG + "#frag",
            IG + "\n", "https://127.0.0.1/t/New", SHORT + "/more", b"video", None,
        ):
            with self.assertRaises(ValueError):
                shared_video.Post.parse(invalid)
        for url, metadata in [(IG, IG_INFO), (TT, TT_INFO)]:
            post = shared_video.Post.parse(url)
            with mock.patch.object(shared_video, "redirect", side_effect=AssertionError):
                self.assertEqual(post.resolve(), post)
            self.assertIn("/guide/reel/" if url == IG else "/@finder/video/", post.canonical(metadata))

    def test_short_codes_are_not_generic_redirects(self):
        for url, target in [(SHORT, TT), ("https://vt.tiktok.com/Short", TT),
                            ("https://vm.tiktok.com/Short", TT),
                            ("https://www.instagram.com/share/reel/Abc", IG),
                            ("https://www.instagram.com/share/Abc", IG)]:
            with mock.patch.object(shared_video, "redirect", return_value=target + "/?tracking=discarded") as hop:
                resolved = shared_video.Post.parse(url).resolve()
                self.assertEqual(resolved.source, target)
                hop.assert_called_once_with(url)
        for target in [IG, TT.replace("video", "photo"), SHORT, "https://example.test/photo/1",
                       "https://www.tiktok.com:443/t/x", "https://user@www.tiktok.com/t/x", "http://127.0.0.1/"]:
            with mock.patch.object(shared_video, "redirect", return_value=target):
                with self.assertRaises(ValueError):
                    shared_video.Post.parse(SHORT).resolve()
        with mock.patch.object(shared_video, "redirect", return_value="https://www.instagram.com/guide/reels/Fresh-1/"):
            self.assertEqual(shared_video.Post.parse("https://www.instagram.com/share/reel/X").resolve().source, IG)

    def test_verified_creator_and_post_required_before_publishing(self):
        for url, info in ((IG, IG_INFO), (TT, TT_INFO)):
            post = shared_video.Post.parse(url)
            for bad in [dict(id="other"), dict(extractor_key="Generic"), dict(entries=[]),
                        dict(_type="playlist"), dict(availability="private"), dict(availability="needs_auth"),
                        dict(availability="subscriber_only"), dict(is_live=True), dict(live_status="is_live"),
                        dict(duration=float("nan")), dict(duration=-1), dict(uploader=None, channel=None),
                        dict(uploader="bad/tag", channel="bad/tag")]:
                with self.assertRaises(ValueError):
                    post.canonical(info | bad)
        with self.assertRaises(ValueError):
            shared_video.Post.parse(TT).canonical(TT_INFO | dict(uploader="another"))
        with self.assertRaises(ValueError):
            shared_video.Post.parse(IG).canonical(IG_INFO | dict(channel="login"))

    def test_shared_pairing_cannot_open_on_a_list_only_build(self):
        access = reader.shared_keys()
        config = dict(posts=[], session=str(uuid.uuid4()), expires=1, shared=access)
        self.assertEqual(pair_device.minimum_build(config), 43)
        for malformed in [config | dict(posts=[{}]), config | dict(shared={}), config | dict(unknown=1),
                          config | dict(shared=access | dict(key="oops")),
                          config | dict(shared=access | dict(key=access["lookupKey"]))]:
            with self.assertRaises(ValueError):
                pair_device.minimum_build(malformed)

    def test_only_the_named_bounded_request_is_copied(self):
        exchange = reader.Exchange(uuid.uuid4(), device=str(uuid.uuid4()))
        name = "s" + "a" * 64 + "-" + str(uuid.uuid4()).upper() + ".ask"
        def apple(action, kind, src, remote, dest, local):
            self.assertEqual((action, kind, src, remote, dest),
                             ("copy", "from", "--source", exchange.folder + "/" + name, "--destination"))
            local.write_bytes(bytes(77))
        with mock.patch.object(exchange, "apple", side_effect=apple) as call:
            self.assertEqual(exchange.get(name), bytes(77))
            for other in ("0-1.ask", name + "/../", "ready", "s" + "a" * 64 + "-result.box"):
                with self.assertRaises(ValueError):
                    exchange.get(other)
            self.assertEqual(call.call_count, 1)
        with tempfile.TemporaryDirectory() as folder:
            exchange.local = Path(folder)
            path = exchange.local / name
            path.write_bytes(bytes(541))
            with self.assertRaises(ValueError):
                exchange.get(name)
            path.unlink()
            path.symlink_to(exchange.local / "other")
            with self.assertRaises(ValueError):
                exchange.get(name)

    def test_reader_publishes_only_anonymous_verified_media_and_bounded_captions(self):
        published = []
        target = shared_video.Post.parse(IG)
        def run(override):
            info = IG_INFO | {"description": "Rose tea"} | override
            with tempfile.TemporaryDirectory() as directory:
                folder = Path(directory)
                factory = mock.MagicMock()
                def extract(address, download):
                    self.assertEqual(address, IG)
                    self.assertTrue(download)
                    config = factory.call_args.args[0]
                    self.assertNotIn("cookiefile", config)
                    self.assertNotIn("cookiesfrombrowser", config)
                    self.assertNotIn("username", config)
                    self.assertTrue(config["noplaylist"])
                    self.assertEqual(config["proxy"], "")
                    if not config["match_filter"](info):
                        (folder / "source.mp4").write_bytes(b"test video")
                    return info
                factory.return_value.__enter__.return_value.extract_info.side_effect = extract
                stub = mock.Mock(YoutubeDL=factory)
                fake = dict(sampled=4, speech="Hello", frames=[], partial=False, seconds=12)
                with mock.patch.dict("sys.modules", {"yt_dlp": stub}), \
                     mock.patch.object(reader, "evidence", return_value=fake), mock.patch("builtins.print"):
                    return reader.collect(target, folder, published.append, "model", "vision")
        for invalid in [dict(availability="private"), dict(availability="needs_auth"), dict(id="Other")]:
            with self.assertRaises(ValueError):
                run(invalid)
        self.assertEqual(published, [])
        with self.assertRaises(ValueError):
            run(dict(duration=240))
        self.assertEqual(len(published), 1)
        self.assertEqual(published[0]["state"], "caption")
        ready = run({})
        self.assertEqual(ready["state"], "ready")
        self.assertEqual(ready["canonical"], IG.replace("/reel/", "/guide/reel/"))
        self.assertEqual(ready["canonical"], published[-1]["canonical"])

    def test_locked_transfer_retries_but_an_unreadable_request_cannot_start_a_worker(self):
        exchange = reader.Exchange(uuid.uuid4(), device=str(uuid.uuid4()))
        name = "s" + "f" * 64 + "-" + str(uuid.uuid4()).upper() + ".ask"
        create = mock.Mock()
        worker = reader.SharedService(exchange, reader.shared_keys(), "helper", create)
        with mock.patch.object(exchange, "get", side_effect=[OSError(), bytes(71)]) as get, \
             mock.patch.object(reader, "shared_packet", side_effect=reader.subprocess.CalledProcessError(2, "helper")):
            for _ in range(4):
                worker.step({"ready", name})
            self.assertFalse(create.called)
            self.assertEqual(get.call_count, 2)
            self.assertFalse(worker.pending)

    def test_one_share_one_job_without_registration_even_on_transfer_retry(self):
        session = uuid.uuid4()
        access = reader.shared_keys()
        token = "s" + hmac.new(base64.b64decode(access["lookupKey"]), IG.encode(), hashlib.sha256).hexdigest()
        def ask(identifier):
            return f"{identifier}-{str(uuid.uuid4()).upper()}.ask"
        first, repeat = ask(token), ask(token)
        wrong = ask("s" + "f" * 64)
        store = reader.Exchange(session, device=str(uuid.uuid4()))
        seen = []
        def fetch(item, work, publish):
            seen.append(item.source)
            return dict(state="ready", canonical=item.canonical(IG_INFO), caption="New")
        with tempfile.TemporaryDirectory() as directory, concurrent.futures.ThreadPoolExecutor(1) as pool:
            def create(item):
                return reader.Job(item, pool, fetch, directory)
            worker = reader.SharedService(store, access, "helper", create)
            def crypto(vision, session, name, key, body, *, opening):
                if opening:
                    return IG.encode()
                self.assertEqual(name, token + "-result.box")
                self.assertIn(b"/guide/reel/Fresh-1", body)
                return bytes(55)
            with mock.patch.object(reader, "shared_packet", side_effect=crypto), \
                 mock.patch.object(store, "get", return_value=bytes(51)) as get, \
                 mock.patch.object(store, "put", side_effect=[OSError(), None]) as deliver:
                worker.step({first})
                worker.step({"ready", "other.ask", "0-" + str(uuid.uuid4()).upper() + ".ask"})
                self.assertFalse(get.called)
                worker.step({"ready", wrong})
                self.assertFalse(seen)
                worker.step({"ready", first})
                worker.jobs[token].future.result(timeout=3)
                for _ in range(4):
                    worker.step({"ready", first, repeat})
                self.assertEqual(seen, [IG])
                self.assertEqual(deliver.call_count, 2)
                self.assertEqual(deliver.call_args.args[0], token + "-result.box")
                self.assertFalse(worker.complete)
                self.assertFalse(worker.pending)
