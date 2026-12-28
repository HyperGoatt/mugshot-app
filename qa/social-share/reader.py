#!/usr/bin/env python3
"""Foreground macOS test reader for a fixed list or one explicitly shared public video at a time.

Apple developer tools carry a slot or a sealed request and a sealed reply.
No network listener, account cookies, third-party AI or hosted writes.
"""
from __future__ import annotations

import argparse
import base64
import concurrent.futures
import dataclasses
import hashlib
import hmac
import json
import math
import os
from pathlib import Path
import re
import secrets
import shutil
import subprocess
import sys
import tempfile
import threading
import time
from uuid import UUID, uuid4

if __name__ == "__main__":
    # The development kit uses python -I, which omits the script directory.
    sys.path.insert(0, str(Path(__file__).resolve().parent))
import shared_video

MAX_BYTES = 48 * 1024 * 1024
MAX_TEXT = 8192
TTL = 6 * 3600


@dataclasses.dataclass(frozen=True)
class Grant:
    source: str
    canonical: str
    platform: str
    creator: str
    post_id: str

    def matches(self, info):
        # TikTok's uploader_id is numeric. Its uploader holds the handle.
        # On Instagram channel is the username. Never match a display name.
        creator = info.get("uploader" if self.platform == "TikTok" else "channel")
        duration = info.get("duration")
        return (info.get("extractor_key") == self.platform and
                str(info.get("id")) == self.post_id and creator == self.creator and
                info.get("_type", "video") == "video" and "entries" not in info and
                (duration is None or (isinstance(duration, (int, float)) and 0 < duration <= 120)))


def grant(post):
    if not isinstance(post, dict) or set(post) != {"source", "canonical"}:
        raise ValueError("Expected a source and creator-qualified canonical URL")
    source, canonical = post["source"], post["canonical"]
    if not all(isinstance(x, str) and 1 <= len(x) <= 512 for x in (source, canonical)):
        raise ValueError("Invalid post address")
    tt = re.fullmatch(r"https://www\.tiktok\.com/@([A-Za-z0-9_.-]{1,64})/video/([0-9]{1,32})/?", canonical)
    if tt and (source.rstrip("/") == canonical.rstrip("/") or
               re.fullmatch(r"https://(?:www\.tiktok\.com/t|v[mt]\.tiktok\.com)/[A-Za-z0-9_-]{1,128}/?", source)):
        return Grant(source, canonical, "TikTok", *tt.groups())
    ig = re.fullmatch(r"https://www\.instagram\.com/([a-zA-Z0-9_][a-zA-Z0-9_.]{0,29})/reel/([a-zA-Z0-9_-]{1,128})/?", canonical)
    if ig and (source.rstrip("/") == canonical.rstrip("/") or
               re.fullmatch(r"https://www\.instagram\.com/reels?/" + re.escape(ig[2]) + "/?", source)):
        return Grant(source, canonical, "Instagram", *ig.groups())
    raise ValueError("Unsupported or mismatched post")


def load_grants(raw):
    posts = json.loads(raw)
    if not isinstance(posts, list) or not 1 <= len(posts) <= 24:
        raise ValueError("Provide a bounded list of approved posts")
    items = [grant(post) for post in posts]
    if (len({(g.platform, g.post_id) for g in items}) != len(items) or
            len({g.source.rstrip("/") for g in items}) != len(items)):
        raise ValueError("Duplicate post")
    return items


def clean(text, limit):
    text = re.sub(r"(?i)(?:\S+@\S+|(?:\w+://|www\.)\S+)", "", text)
    return text.encode()[:limit].decode(errors="ignore").strip()


class Job:
    """One in-memory task per grant. Publish early, discard files on every exit."""

    def __init__(self, item, pool, fetch, root):
        self.item, self.pool, self.fetch, self.root = item, pool, fetch, root
        self.lock = threading.Lock()
        self.future = None
        self.retry_at = 0.0
        self.current = {"state": "reading"}

    def read(self):
        with self.lock:
            retryable = self.current["state"] == "unavailable" or (
                self.current["state"] == "caption" and self.current.get("partial"))
            if self.future is None or (self.future.done() and retryable
                                       and time.monotonic() >= self.retry_at):
                self.current = {"state": "reading"}
                self.future = self.pool.submit(self._run)
            return self.current

    def publish(self, result):
        with self.lock:
            self.current = result

    def _run(self):
        try:
            with tempfile.TemporaryDirectory(dir=self.root) as work:
                result = self.fetch(self.item, Path(work), self.publish)
            self.publish(result)
        except Exception:
            # Never expose extractor errors, signed URLs or internal paths.
            with self.lock:
                self.retry_at = time.monotonic() + 30
                if self.current["state"] == "caption" and self.current.get("caption"):
                    self.current = {**self.current, "partial": True}
                else:
                    self.current = {"state": "unavailable"}


def command(*args, timeout=30):
    return subprocess.run(args, stdin=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                          stdout=subprocess.PIPE, check=True, timeout=timeout).stdout


def evidence(video, folder, model, vision):
    # Every subprocess receives a local, validated file and fixed arguments.
    data = json.loads(command("ffprobe", "-v", "error", "-protocol_whitelist", "file",
                              "-show_entries", "stream=codec_type,width,height:format=duration",
                              "-of", "json", video, timeout=8))
    duration = float(data["format"]["duration"])
    tracks = data["streams"]
    visual = [s for s in tracks if s["codec_type"] == "video"]
    if (not 0 < duration <= 120 or len(visual) != 1 or
            not 0 < visual[0]["width"] * visual[0]["height"] <= 4096 * 2304):
        raise ValueError("Unsupported movie")
    # Sample the center of each interval, as in SousVid. Decode in one pass.
    count = min(36, math.ceil(duration / 2))
    decode = ["ffmpeg", "-nostdin", "-loglevel", "error", "-xerror", "-threads", "4", "-protocol_whitelist",
              "file", "-i", video, "-t", "120"]
    audio = any(s["codec_type"] == "audio" for s in tracks)
    # Match Reel2Trip's mono 16 kHz preprocessing. Changing the codec
    # changes Whisper's sentence breaks and the resulting cooking steps.
    clip = folder / "audio.mp3"
    audio_out = ["-t", "120", "-vn", "-ar", "16000", "-ac", "1", "-b:a", "64k", clip] if audio else []
    command(*decode, "-an", "-vf", f"fps={count}/{duration},scale=640:1280:force_original_aspect_ratio=decrease",
            "-frames:v", str(count), "-q:v", "3", folder / "frame%03d.jpg", *audio_out, timeout=50)
    paths = sorted(folder.glob("frame*.jpg"))
    if not paths:
        raise ValueError("No decoded frames")
    speech = ""
    with concurrent.futures.ThreadPoolExecutor(1) as pool:
        scan = pool.submit(command, vision, *paths, timeout=65)
        if audio:
            speech = clean(command("whisper-cli", "-m", model, "-f", clip, "-t", "4",
                                   "-np", "-nt", timeout=90).decode(), MAX_TEXT)
        lines = json.loads(scan.result())
    if len(lines) != len(paths):
        raise ValueError("Incomplete frame analysis")
    frames, seen = [], set()
    for i, line in enumerate(lines):
        text = clean(line, 640)
        if text and text not in seen:
            seen.add(text)
            frames.append({"position": int(duration * (i + 0.5) / count), "text": text})
    return {"frames": frames, "speech": speech, "seconds": duration, "sampled": len(paths),
            "partial": len(paths) != count or (audio and not speech)}


# Unlabelled subtitles, appliance buttons and the narrator's introduction
# otherwise look like a list of ingredients to a line-based recipe reader.
# For an absent caption, select only grounded fragments for manual review.
_NUMBERS = {"a": "1", "an": "1", "one": "1", "two": "2", "three": "3", "four": "4",
            "five": "5", "six": "6", "eight": "8", "ten": "10", "double": "2",
            "half a": "1/2", "half an": "1/2", "one half": "1/2",
            "a quarter": "1/4", "one quarter": "1/4", "one fourth": "1/4"}
_UNITS = r"(?:shots?|pinch|cups?|oz|ounces?|g|grams?|ml|milliliters?|tsp|tbsp|teaspoons?|tablespoons?)"
_AMOUNT = re.compile(
    r"(?<![\w./-])(" + "|".join(_NUMBERS) + r"|\d{1,3}(?:[./]\d{1,3})?)\s*(" + _UNITS +
    r")\s+(?:of\s+)?(?:my\s+)?([a-z][a-z'-]*(?:\s+[a-z][a-z'-]*){0,3}?)"
    r"(?=$|[,.!?]|\s+(?:and|then|before|after|until|let|into|once|over|followed|to|in|of choice|you're|it's)\b)", re.I)
_TITLE = re.compile(r"\b(?:today (?:we|i) make|let['’]s make|here['’]s how to make|recipe for)"
                    r" (?:an? |my )?((?:[a-z'-]+ ){0,4}?(?:latte|tea|mocha|cold brew|syrup|foam|sauce|matcha))"
                    r"(?=[.!?,]|$)", re.I)
_SHOP = re.compile(r"(?:^|[.!?]\s+)(?:(?:Of course|Next up), )?([A-Z][\w'’-]*(?: [A-Z][\w'’-]*){0,3} "
                   r"(?:Cafe|Coffee|Roasters|Coffeehouse)) (?:also )?(?:made the list|is my (?:first|next) stop)\b")


def speech_for_review(text, frames):
    text = " ".join(text.split())
    stops = list(dict.fromkeys(_SHOP.findall(text)))
    if stops:
        return "\n".join("Cafe: " + name for name in stops[:12])
    titles = list(_TITLE.finditer(text))
    # A named homemade batch inside a drink is ambiguous unless the screen
    # independently labels that batch. Never merge two narrated recipes.
    if not titles:
        titles = list(re.finditer(r"\bwith (?:my |our )?homemade ((?:[a-z'-]+ ){1,4}?(syrup|sauce|foam))\b", text, re.I))
        if len(titles) != 1 or not any("homemade " + titles[0][2].lower() in f["text"].lower() for f in frames):
            return ""
    if len(titles) != 1:
        return ""
    title = titles[0]
    body = text[title.end():]
    if re.search(r"\b(?:let['’]s make|next recipe|for the (?:drink|latte|syrup))\b", body, re.I):
        return ""
    portions = {}
    for match in _AMOUNT.finditer(body):
        number, unit, name = (s.lower() for s in match.groups())
        lead = re.split(r"[.!?]", body[max(0, match.start()-96):match.start()])[-1]
        if (re.search(r"\b(?:without|don['’]t|never|not|skip|instead|or|between|minus)\b", lead, re.I)
                or re.search(r"\b(?:around|about|roughly|approximately|another|to|\d)\s*$", lead, re.I)
                or re.search(r"\b(?:and|for|with|then|if|when|more|than|that|this|my)\b", name)
                or (number == "double" and unit != "shot")):
            continue
        if name in portions or number.startswith("0") or number.endswith("/0"):
            return ""
        if number == "double":
            unit = "shots"
        optional = " (optional)" if re.search(r"\boptional\b", lead, re.I) else ""
        portions[name] = f"{_NUMBERS.get(number, number)} {unit} {name}{optional}"
    if not 2 <= len(portions) <= 12:
        return ""
    # These are excerpted quantities, not an inferred method. The app marks
    # the draft incomplete and requires a person to check the original.
    return "\n".join(["Recipe: " + title[1], *portions.values()])


def for_review(caption, movie):
    if any(word[0] not in "#@" and any(c.isalnum() for c in word) for word in caption.split()):
        return movie
    frames = []
    for frame in movie["frames"]:
        lines = [line.strip() for line in frame["text"].splitlines() if line.strip()]
        places = [line for line in lines if re.match(r"^(?:📍|(?:cafe|coffee shop|location)\s*:)", line, re.I)]
        if places:
            frames.append(dict(frame, text="\n".join(places)))
        elif (lines and re.match(r"^(?:drink|recipe)\s*:\s*\w", lines[0], re.I)
              and sum(bool(_AMOUNT.fullmatch(line)) for line in lines[1:]) >= 2):
            measured = [line for line in lines[1:] if _AMOUNT.fullmatch(line)]
            steps = [line for line in lines[1:] if re.match(r"^(?:stir|pour|mix|brew|whisk|simmer|serve)\b", line, re.I)]
            frames.append(dict(frame, text="\n".join([lines[0], *measured, *steps])))
    speech = "" if frames else speech_for_review(movie["speech"], movie["frames"])
    return dict(movie, frames=frames, speech=speech, partial=True)


class Quiet:
    """yt-dlp diagnostics can contain signed URLs. Keep them out of logs."""

    def debug(self, *args, **kwargs):
        pass

    info = warning = error = debug


def collect(item, folder, publish, model, vision):
    import yt_dlp

    start = time.monotonic()
    caption = None
    dynamic = isinstance(item, shared_video.Post)
    target = item.resolve() if dynamic else item
    canonical = None

    def verify(info, *, incomplete=False):
        nonlocal caption, canonical
        if incomplete:
            return
        if dynamic:
            canonical = target.canonical(info)
        elif item.matches(info):
            canonical = item.canonical
        else:
            return "Unexpected identity"
        caption = clean(info.get("description") or "", MAX_TEXT)
        if caption:
            print(f"{item.platform} caption · {round(time.monotonic()-start, 2)}s", flush=True)
            publish({"state": "caption", "caption": caption, "canonical": canonical})
        if (info.get("duration") or 0) > 120:
            return "Movie exceeds the local processing limit"
        return None

    def progress(event):
        if event.get("downloaded_bytes", 0) > MAX_BYTES:
            raise ValueError("File is too large")

    # A short URL has already resolved to a concrete, validated video in shared mode.
    # No caller-supplied executable, arguments or output path.
    options = {
        "format": "best[ext=mp4][protocol=https]/bestvideo[ext=mp4][protocol=https]+bestaudio[ext=m4a][protocol=https]",
        "outtmpl": str(folder / "source.%(ext)s"), "merge_output_format": "mp4",
        "allowed_extractors": ["vm[.]tiktok", "TikTok", "Instagram"], "noplaylist": True,
        "cachedir": False, "proxy": "", "js_runtimes": {}, "remote_components": [],
        "quiet": True, "no_warnings": True, "logger": Quiet(), "noprogress": True,
        "socket_timeout": 15, "retries": 0, "fragment_retries": 0, "extractor_retries": 0,
        "match_filter": verify, "progress_hooks": [progress], "max_filesize": MAX_BYTES,
    }
    with yt_dlp.YoutubeDL(options) as client:
        info = client.extract_info(target.source, download=True)
    movie = folder / "source.mp4"
    if (not info or caption is None or (target.canonical(info) != canonical if dynamic else not item.matches(info))
            or movie.is_symlink()
            or not movie.is_file() or not 0 < movie.stat().st_size <= MAX_BYTES):
        raise ValueError("Missing verified media")
    result = evidence(movie, folder, model, vision)
    print(f'{item.platform} verified · {result["sampled"]} frames · {len(result["speech"])} '
          f'speech characters · {round(time.monotonic()-start, 2)}s', flush=True)
    return {"state": "ready", "caption": caption, "canonical": canonical, **for_review(caption, result)}


GROUP = "group.co.mugshot.app.candlewood"
NONCE = r"[0-9A-F]{8}-(?:[0-9A-F]{4}-){3}[0-9A-F]{12}"
SLOT = r"(?:[0-9]|1[0-9]|2[0-3])"
TOKEN = r"s[0-9a-f]{64}"
REQUEST = re.compile(rf"({TOKEN})-({NONCE})\.ask")


def shared_keys():
    return {field: base64.b64encode(secrets.token_bytes(32)).decode() for field in ("key", "lookupKey")}


def shared_packet(vision, session, name, key, body, *, opening):
    fields = dict(session=str(session).upper(), name=name, key=key, body=base64.b64encode(body).decode())
    mode = "--open-request" if opening else "--seal-shared"
    return subprocess.run([vision, mode], input=json.dumps(fields).encode(), check=True,
                          stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, timeout=6).stdout


def seal(vision, session, slot, key, body):
    fields = dict(session=str(session).upper(), slot=slot, key=key,
                  body=base64.b64encode(body).decode())
    return subprocess.run([vision, "--seal"], input=json.dumps(fields).encode(), check=True,
                          stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, timeout=6).stdout


class Exchange:
    """Use only this session's cache. Copy only bounded, named, encrypted requests in shared mode."""

    def __init__(self, session, *, device=None, simulator=None):
        if not isinstance(session, UUID) or bool(device) == bool(simulator):
            raise ValueError("Choose one paired phone or disposable simulator")
        if not re.fullmatch(r"[a-fA-F0-9-]{20,42}", device or simulator):
            raise ValueError("Invalid Apple device identifier")
        self.device = device
        self.session = session
        self.folder = "Library/Caches/MugshotReader-" + str(session).upper()
        self.local = None
        if simulator:
            group = command("xcrun", "simctl", "get_app_container", simulator,
                            "co.mugshot.app", GROUP).decode().strip()
            if not group or not Path(group).is_absolute() or not Path(group).is_dir():
                raise ValueError("Install the development app first")
            self.local = Path(group) / self.folder

    def apple(self, action, kind, *args):
        operation = ["xcrun", "devicectl", "device", action, kind, "--device", self.device,
                     "--domain-type", "appGroupDataContainer", "--domain-identifier", GROUP,
                     "--timeout", "12", *args]
        result = subprocess.run(operation, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                                stderr=subprocess.DEVNULL, timeout=16)
        if result.returncode:
            raise OSError("Developer channel unavailable")

    def names(self):
        if self.local:
            if not self.local.is_dir() or self.local.is_symlink():
                return set()
            return {entry.name for entry in self.local.iterdir()}
        with tempfile.TemporaryDirectory() as temp:
            file = Path(temp) / "names.json"
            self.apple("info", "files", "--subdirectory", self.folder, "--no-recurse", "--json-output", file)
            return {entry["name"] for entry in json.loads(file.read_bytes())["result"]["files"]
                    if not REQUEST.fullmatch(entry["name"]) or
                    (entry["resources"].get("isDirectory") is False and not entry["resources"].get("isSymbolicLink")
                     and 29 <= entry["metadata"]["size"] <= 540)}

    @staticmethod
    def requests(names, limit):
        if "ready" not in names:
            return set()
        result = set()
        for name in names:
            match = re.fullmatch(rf"({SLOT})-({NONCE})\.ask", name)
            if match and int(match[1]) < limit:
                result.add((int(match[1]), match[2]))
        return result

    def get(self, name):
        if not REQUEST.fullmatch(name):
            raise ValueError("Incorrect request name")

        def read(path):
            if path.is_symlink() or not path.is_file() or not 29 <= path.stat().st_size <= 540:
                raise ValueError("Invalid request")
            return path.read_bytes()

        if self.local:
            if self.local.is_symlink():
                raise OSError("Unexpected simulator cache")
            return read(self.local / name)
        with tempfile.TemporaryDirectory() as temp:
            target = Path(temp) / "input"
            self.apple("copy", "from", "--source", self.folder + "/" + name, "--destination", target)
            return read(target)

    def put(self, name, body):
        if not re.fullmatch(rf"(?:{SLOT}|{TOKEN})-(?:(?:result|caption)\.box|{NONCE}\.failed)", name):
            raise ValueError("Incorrect result name")
        if not 29 <= len(body) <= 131100:
            raise ValueError("Invalid result size")
        if self.local:
            if self.local.is_symlink():
                raise OSError("Unexpected simulator cache")
            with tempfile.NamedTemporaryFile(dir=self.local, delete=False) as work:
                work.write(body)
            os.replace(work.name, self.local / name)
        else:
            with tempfile.TemporaryDirectory() as temp:
                file = Path(temp) / "reply"
                file.write_bytes(body)
                self.apple("copy", "to", "--source", file, "--destination", self.folder + "/" + name)


class Service:
    """A new marker may retry a failed read. A transfer retry never restarts extraction."""

    def __init__(self, transport, jobs, posts, vision):
        self.transport, self.jobs, self.posts, self.vision = transport, jobs, posts, vision
        self.seen, self.sent, self.pending = set(), set(), set()

    @property
    def complete(self):
        return all(f"{i}-result.box" in self.sent for i in range(len(self.jobs)))

    def requests(self, names):
        return self.transport.requests(names, len(self.jobs))

    def reply(self, i, name, state):
        body = json.dumps(dict(state, canonical=self.jobs[i].item.canonical), ensure_ascii=False).encode()
        return seal(self.vision, self.transport.session, i, self.posts[i]["key"], body)

    def step(self, names):
        requests = self.requests(names)
        for request in sorted(requests - self.seen):
            i, _ = request
            if f"{i}-result.box" not in self.sent:
                self.jobs[i].read()
                self.pending.add(request)
        self.seen.update(requests)
        for i, nonce in sorted(self.pending):
            job = self.jobs[i]
            with job.lock:
                state = job.current
            if state["state"] == "reading":
                continue
            failed = state["state"] == "unavailable" or (state["state"] == "caption" and state.get("partial"))
            name = f"{i}-{nonce}.failed" if failed else f"{i}-result.box" if state["state"] == "ready" else f"{i}-caption.box"
            if name not in self.sent:
                try:
                    self.transport.put(name, self.reply(i, name, state))
                except (OSError, subprocess.SubprocessError):
                    continue
                self.sent.add(name)
                print(f"Delivered {job.item.platform} {state['state']}.", flush=True)
            if failed or state["state"] == "ready":
                self.pending.discard((i, nonce))


class SharedService(Service):
    """Only an authenticated request can start a job. Pairing alone does no work."""

    def __init__(self, transport, access, vision, create):
        super().__init__(transport, {}, [], vision)
        self.access = access
        self.create = create
        self.lookup = base64.b64decode(access["lookupKey"], validate=True)

    @property
    def complete(self):
        # A person can choose a different video until they stop the test or the session expires.
        return False

    def requests(self, names):
        result = set()
        if "ready" not in names:
            return result
        for name in sorted(names):
            match = REQUEST.fullmatch(name)
            if not match or match.groups() in self.seen:
                continue
            token, nonce = match.groups()
            if len(self.pending) + len(result) >= 8:
                break
            try:
                packet = self.transport.get(name)
                data = shared_packet(self.vision, self.transport.session, name, self.access["key"], packet, opening=True)
                expected = "s" + hmac.new(self.lookup, data, hashlib.sha256).hexdigest()
                if not hmac.compare_digest(token, expected):
                    raise ValueError("Request identity mismatch")
                item = shared_video.Post.parse(data.decode("ascii"))
            except (OSError, subprocess.TimeoutExpired):
                continue  # Retry the same transfer when the device is available.
            except (ValueError, subprocess.CalledProcessError):
                self.seen.add((token, nonce))
                continue
            if token not in self.jobs:
                self.jobs[token] = self.create(item)
            result.add((token, nonce))
        return result

    def reply(self, i, name, state):
        body = json.dumps({"canonical": "", **state}, ensure_ascii=False).encode()
        return shared_packet(self.vision, self.transport.session, name, self.access["key"], body, opening=False)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--approved", type=Path, help="Private, operator-verified JSON array")
    mode.add_argument("--shared-videos", action="store_true", help="Read public videos actively shared in this test")
    parser.add_argument("--pair", required=True, type=Path, help="Create one private pairing outside the repo")
    parser.add_argument("--model", required=True, type=Path, help="Installed whisper.cpp model")
    parser.add_argument("--vision", required=True, type=Path, help="Compiled ReadFrames executable")
    target = parser.add_mutually_exclusive_group(required=True)
    target.add_argument("--device", help="Paired development iPhone identifier")
    target.add_argument("--simulator", help="Dedicated iOS Simulator identifier")
    args = parser.parse_args()
    root = Path(__file__).resolve().parents[2]
    if any(x is not None and x.resolve().is_relative_to(root) for x in [args.approved, args.pair]):
        parser.error("Keep approvals and pairing outside the checkout")
    if (not args.model.is_file() or not os.access(args.vision, os.X_OK) or
            not all(shutil.which(name) for name in ("ffmpeg", "ffprobe", "whisper-cli"))):
        parser.error("Install the local runtime before pairing")
    os.umask(0o077)
    os.environ["YTDLP_NO_PLUGINS"] = "1"
    items = load_grants(args.approved.read_text()) if args.approved else []
    # Refuse to start if the private runtime is missing.
    import yt_dlp
    if not hasattr(yt_dlp, "YoutubeDL"):
        parser.error("Install yt-dlp in the private runtime")

    def fetch(item, folder, publish):
        return collect(item, folder, publish, args.model, args.vision)

    session = uuid4()
    transport = Exchange(session, device=args.device, simulator=args.simulator)
    with (tempfile.TemporaryDirectory() as temporary,
          concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool):
        posts = [dict(source=item.source, canonical=item.canonical,
                      key=base64.b64encode(secrets.token_bytes(32)).decode()) for item in items]
        expires = int(time.time()) + TTL
        pairing = dict(session=str(session).upper(), posts=posts, expires=expires)
        if args.shared_videos:
            pairing["shared"] = shared_keys()
            service = SharedService(transport, pairing["shared"], args.vision,
                                    lambda item: Job(item, pool, fetch, temporary))
            mode_label = "public videos you share during this test"
        else:
            jobs = [Job(item, pool, fetch, temporary) for item in items]
            service = Service(transport, jobs, posts, args.vision)
            mode_label = f"{len(items)} approved posts"
        encoded = json.dumps(pairing)
        with args.pair.open("x") as handle:
            handle.write(encoded)
        print(f"Waiting for Mugshot with {mode_label}.", flush=True)
        connected = False
        try:
            while time.time() < expires and not service.complete:
                try:
                    names = transport.names()
                except (OSError, subprocess.TimeoutExpired):
                    names = set()
                if "ready" in names:
                    if not connected:
                        print("Mugshot connected. Share a public video." if args.shared_videos else
                              "Mugshot connected. Share an approved post.", flush=True)
                        connected = True
                    service.step(names)
                if not service.complete:
                    time.sleep(0.15 if args.simulator else 0.35 if names else 1.5)
            if service.complete:
                print("All approved results delivered. The reader has stopped.", flush=True)
        except KeyboardInterrupt:
            pass
        finally:
            if args.pair.is_file() and args.pair.read_text() == encoded:
                args.pair.unlink()


if __name__ == "__main__":
    main()
